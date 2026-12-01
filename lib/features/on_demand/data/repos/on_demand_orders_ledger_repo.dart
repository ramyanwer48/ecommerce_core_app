import 'dart:math' as math;
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:ecommerce_core_app/features/on_demand/core/on_demand_ui.dart';
import 'package:ecommerce_core_app/features/on_demand/data/models/on_demand_config_model.dart';
import 'package:ecommerce_core_app/features/on_demand/data/models/on_demand_ledger_model.dart';
import 'package:ecommerce_core_app/features/on_demand/data/models/on_demand_order_model.dart';
import 'package:ecommerce_core_app/features/on_demand/data/models/on_demand_product_model.dart';
import 'package:ecommerce_core_app/features/on_demand/data/models/on_demand_runner_model.dart';
import 'package:ecommerce_core_app/features/on_demand/data/models/on_demand_supplier_model.dart';
import 'package:ecommerce_core_app/features/on_demand/data/repos/on_demand_core_repo.dart';

typedef _DocRef = DocumentReference<OnDemandJsonMap>;
typedef _DocSnap = DocumentSnapshot<OnDemandJsonMap>;

class OnDemandProfitSummary {
  final double totalSales;
  final double totalWholesaleCost;
  final double totalRunnerExpenses;
  final double totalShippingExpenses;
  final double totalOtherExpenses;
  final double netProfit;
  final int deliveredOrdersCount;
  final int returnedOrdersCount;
  final int activeOrdersCount;

  const OnDemandProfitSummary({
    this.totalSales = 0.0,
    this.totalWholesaleCost = 0.0,
    this.totalRunnerExpenses = 0.0,
    this.totalShippingExpenses = 0.0,
    this.totalOtherExpenses = 0.0,
    this.netProfit = 0.0,
    this.deliveredOrdersCount = 0,
    this.returnedOrdersCount = 0,
    this.activeOrdersCount = 0,
  });
}

class EscalationOutcome {
  final bool escalatedToBackup;
  final String? newSupplierId;
  final String? newSupplierName;
  final bool marginGuardrailBlocked;
  final List<OnDemandProductModel> smartRescueSuggestions;

  const EscalationOutcome({
    required this.escalatedToBackup,
    this.newSupplierId,
    this.newSupplierName,
    this.marginGuardrailBlocked = false,
    this.smartRescueSuggestions = const [],
  });
}

class OnDemandOrdersLedgerRepo {
  final FirebaseFirestore _firestore;
  final OnDemandCoreRepo _coreRepo;

  OnDemandOrdersLedgerRepo({
    FirebaseFirestore? firestore,
    OnDemandCoreRepo? coreRepo,
  })  : _firestore = firestore ?? FirebaseFirestore.instance,
        _coreRepo = coreRepo ?? OnDemandCoreRepo(firestore: firestore);

  String _generateMagicToken() {
    const chars = 'ABCDEFGHJKLMNPQRSTUVWXYZabcdefghijkmnopqrstuvwxyz23456789';
    final rand = math.Random.secure();
    return List.generate(24, (_) => chars[rand.nextInt(chars.length)]).join();
  }

  // =======================================================
  // 1. الاستماع اللحظي للأوردرات والدفتر المحاسبي
  // =======================================================

  Stream<List<OnDemandOrderModel>> watchOrders({
    OnDemandOrderStatus? statusFilter,
  }) {
    return _firestore
        .collection(OnDemandCollections.orders)
        .snapshots()
        .map((snap) {
      final list = snap.docs
          .map((d) => OnDemandOrderModel.fromJson(d.data(), d.id))
          .where((o) => statusFilter == null || o.status == statusFilter)
          .toList();
      list.sort((a, b) => b.createdAt.compareTo(a.createdAt));
      return list;
    });
  }

  Stream<List<OnDemandLedgerModel>> watchLedger({
    OnDemandLedgerEntityType? entityType,
    String? entityId,
  }) {
    return _firestore
        .collection(OnDemandCollections.ledger)
        .snapshots()
        .map((snap) {
      final list = snap.docs
          .map((d) => OnDemandLedgerModel.fromJson(d.data(), d.id))
          .where((e) {
        if (entityType != null && e.entityType != entityType) return false;
        if (entityId != null && entityId.isNotEmpty && e.entityId != entityId) {
          return false;
        }
        return true;
      }).toList();
      list.sort((a, b) => b.timestamp.compareTo(a.timestamp));
      return list;
    });
  }

  // =======================================================
  // 2. إنشاء أوردر توريد جديد (منفصل أو ناتج عن تقسيم السلة المختلطة)
  // =======================================================

  Future<OnDemandOrderModel> placeOnDemandOrder({
    required String userId,
    required List<OnDemandJsonMap> rawCartItems,
    required OnDemandJsonMap shippingAddress,
    required String paymentMethod,
    double discountAmount = 0.0,
    double shippingExpense = 0.0,
    String parentCartOrderId = '',
    String notes = '',
  }) async {
    if (rawCartItems.isEmpty) {
      throw Exception('سلة منتجات التوريد فارغة');
    }

    final config = await _coreRepo.getConfig();
    if (!config.isModuleEnabled) {
      throw Exception('قسم منتجات الموردين متوقف مؤقتاً للصيانة');
    }

    final orderRef = _firestore.collection(OnDemandCollections.orders).doc();
    final counterRef = _firestore
        .collection(OnDemandCollections.system)
        .doc(OnDemandCollections.ordersCounterDoc);

    late OnDemandOrderModel createdOrder;

    await _firestore.runTransaction((tx) async {
      // 1. جميع القراءات أولاً
      final counterSnap = await tx.get(counterRef);

      final Map<String, _DocSnap> productSnaps = {};
      for (final raw in rawCartItems) {
        final pid = (raw['productId'] ?? raw['id'] ?? '').toString().trim();
        if (pid.isEmpty) {
          throw Exception('بيانات أحد منتجات التوريد غير مكتملة');
        }
        if (productSnaps.containsKey(pid)) continue;
        final snap = await tx.get(
          _firestore.collection(OnDemandCollections.products).doc(pid),
        );
        if (!snap.exists || snap.data() == null) {
          throw Exception(
            'المنتج ${raw['name'] ?? ''} لم يعد متوفراً في كتالوج الموردين',
          );
        }
        productSnaps[pid] = snap;
      }

      // 2. التحقق والحسابات واختيار أفضل مورد لكل صنف
      int nextNumber = 1001;
      if (counterSnap.exists && counterSnap.data() != null) {
        final lastNum = odParseInt(counterSnap.data()!['lastNumber']);
        nextNumber = (lastNum >= 1000 ? lastNum : 1000) + 1;
      }

      final now = DateTime.now();
      final List<OnDemandOrderItemModel> orderItems = [];
      final Map<String, OnDemandProductModel> updatedConsignmentProducts = {};

      double subtotalSelling = 0.0;
      double totalWholesale = 0.0;
      bool allConsignmentInstant = true;

      for (final raw in rawCartItems) {
        final pid = (raw['productId'] ?? raw['id'] ?? '').toString().trim();
        final qty = odParseInt(raw['quantity'], defaultValue: 1);
        if (qty <= 0) continue;

        final pSnap = productSnaps[pid]!;
        final product = updatedConsignmentProducts[pid] ??
            OnDemandProductModel.fromJson(pSnap.data()!, pSnap.id);

        if (!product.isOrderable(config)) {
          throw Exception(
            'المنتج "${product.name}" غير متاح للطلب حالياً',
          );
        }

        final best = product.bestOffer(config);
        if (best == null) {
          throw Exception(
            'لا يوجد مورد نشط متاح حالياً للمنتج "${product.name}"',
          );
        }

        final bool canUseConsignment =
            best.isConsignment && best.consignmentQty >= qty;
        if (!canUseConsignment) {
          allConsignmentInstant = false;
        } else {
          final newOffers = product.supplierOffers.map((o) {
            if (o.supplierId == best.supplierId) {
              return o.copyWith(consignmentQty: o.consignmentQty - qty);
            }
            return o;
          }).toList();
          updatedConsignmentProducts[pid] = product.copyWith(
            supplierOffers: newOffers,
            updatedAt: now,
          );
        }

        final double cartUnitSelling = odParseDouble(raw['price']);
        final double unitSelling = cartUnitSelling > 0
            ? cartUnitSelling
            : product.effectiveSellingPrice(config);

        final item = OnDemandOrderItemModel(
          productId: product.id,
          productName: product.name,
          imageUrl: product.imageUrl,
          category: product.category,
          quantity: qty,
          unitSellingPrice: unitSelling,
          unitWholesaleCost: best.wholesalePrice,
          supplierId: best.supplierId,
          supplierName: best.supplierName,
          isConsignment: canUseConsignment,
          attemptedSupplierIds: [best.supplierId],
          supplierItemStatus: canUseConsignment ? 'confirmed' : 'pending',
          confirmedAt: canUseConsignment ? now : null,
        );

        orderItems.add(item);
        subtotalSelling = odRoundMoney(subtotalSelling + item.lineSellingTotal);
        totalWholesale = odRoundMoney(totalWholesale + item.lineWholesaleTotal);
      }

      if (orderItems.isEmpty) {
        throw Exception('لم يتم العثور على أصناف صالحة للطلب');
      }

      final primarySupplierId = orderItems.first.supplierId;
      final primarySupplierName = orderItems.first.supplierName;
      final primarySupplierRef = _firestore
          .collection(OnDemandCollections.suppliers)
          .doc(primarySupplierId);
      final primarySupplierSnap = await tx.get(primarySupplierRef);

      final cleanDiscount = odRoundMoney(
        discountAmount.clamp(0.0, subtotalSelling).toDouble(),
      );
      final totalSelling = odRoundMoney(subtotalSelling - cleanDiscount);

      String customerName =
      (shippingAddress['fullName'] ?? '').toString().trim();
      if (customerName.isEmpty) {
        customerName =
            '${shippingAddress['firstName'] ?? ''} ${shippingAddress['lastName'] ?? ''}'
                .trim();
      }
      if (customerName.isEmpty) customerName = 'عميل';

      final customerPhone =
      (shippingAddress['phone'] ?? '').toString().trim();
      final customerAddress =
      (shippingAddress['address'] ?? '').toString().trim();

      String autoRunnerId = '';
      String autoRunnerName = '';
      final double autoRunnerFee = config.defaultRunnerFeeEgp;

      if (primarySupplierSnap.exists && primarySupplierSnap.data() != null) {
        final sData = OnDemandSupplierModel.fromJson(
          primarySupplierSnap.data()!,
          primarySupplierSnap.id,
        );
        autoRunnerId = sData.assignedRunnerId;
        autoRunnerName = sData.assignedRunnerName;
      }

      // 3. تجهيز سجل الأوردر (أمانة فورية vs تأكيد على مرحلتين بـ SLA)
      createdOrder = OnDemandOrderModel(
        id: orderRef.id,
        orderNumber: nextNumber,
        parentCartOrderId: parentCartOrderId,
        userId: userId,
        customerName: customerName,
        customerPhone: customerPhone,
        customerAddress: customerAddress,
        shippingAddress: shippingAddress,
        paymentMethod: paymentMethod,
        items: orderItems,
        status: allConsignmentInstant
            ? OnDemandOrderStatus.supplierConfirmed
            : OnDemandOrderStatus.awaitingSupplier,
        isConsignmentInstant: allConsignmentInstant,
        subtotalSelling: subtotalSelling,
        discountAmount: cleanDiscount,
        totalSellingAmount: totalSelling,
        totalWholesaleCost: totalWholesale,
        runnerExpense: allConsignmentInstant ? 0.0 : autoRunnerFee,
        shippingExpense: odRoundMoney(shippingExpense),
        activeSupplierId: primarySupplierId,
        activeSupplierName: primarySupplierName,
        magicLinkToken: _generateMagicToken(),
        slaExpiresAt: allConsignmentInstant
            ? null
            : now.add(Duration(minutes: config.supplierSlaMinutes)),
        assignedRunnerId: autoRunnerId,
        assignedRunnerName: autoRunnerName,
        supplierPendingPosted: allConsignmentInstant,
        notes: notes.trim(),
        createdAt: now,
        updatedAt: now,
      );

      // 4. جميع الكتابات داخل نفس المعاملة الذرية
      tx.set(
        counterRef,
        {'lastNumber': nextNumber},
        SetOptions(merge: true),
      );

      for (final entry in updatedConsignmentProducts.entries) {
        tx.update(productSnaps[entry.key]!.reference, {
          'supplierOffers':
          entry.value.supplierOffers.map((o) => o.toJson()).toList(),
          'updatedAt': Timestamp.fromDate(now),
        });
      }

      if (primarySupplierSnap.exists) {
        final OnDemandJsonMap supUpdates = {
          'totalOrdersAssigned': FieldValue.increment(1),
          'updatedAt': Timestamp.fromDate(now),
        };
        if (allConsignmentInstant) {
          supUpdates['totalOrdersConfirmed'] = FieldValue.increment(1);
          supUpdates['pendingBalance'] = FieldValue.increment(totalWholesale);

          final pendingLedgerId = OnDemandLedgerModel.supplierPendingId(
            orderRef.id,
            primarySupplierId,
          );
          final pendingLedgerRef = _firestore
              .collection(OnDemandCollections.ledger)
              .doc(pendingLedgerId);
          tx.set(
            pendingLedgerRef,
            OnDemandLedgerModel(
              id: pendingLedgerId,
              entityType: OnDemandLedgerEntityType.supplier,
              entityId: primarySupplierId,
              entityName: primarySupplierName,
              txType: OnDemandLedgerTxType.supplierPendingAccrual,
              orderId: orderRef.id,
              orderNumber: nextNumber,
              debit: 0.0,
              credit: totalWholesale,
              amount: totalWholesale,
              notes: 'بضاعة أمانة — تأكيد فوري لأوردر OD-$nextNumber',
              createdBy: 'system',
              timestamp: now,
            ).toJson(),
          );
        }
        tx.update(primarySupplierRef, supUpdates);
      }

      tx.set(orderRef, createdOrder.toJson());
    });

    return createdOrder;
  }

  // =======================================================
  // 3. تأكيد المورد (من البوت أو الرابط السحري أو الأدمن) + إقرار السعر
  // =======================================================

  Future<void> confirmOrderBySupplier({
    required String orderId,
    required String supplierId,
    double? updatedTotalWholesaleCost,
    String confirmedBy = 'supplier_bot',
  }) async {
    final orderRef =
    _firestore.collection(OnDemandCollections.orders).doc(orderId);
    final supplierRef =
    _firestore.collection(OnDemandCollections.suppliers).doc(supplierId);
    final pendingLedgerId =
    OnDemandLedgerModel.supplierPendingId(orderId, supplierId);
    final ledgerRef =
    _firestore.collection(OnDemandCollections.ledger).doc(pendingLedgerId);

    await _firestore.runTransaction((tx) async {
      // 1. القراءات أولاً
      final orderSnap = await tx.get(orderRef);
      final supplierSnap = await tx.get(supplierRef);
      final ledgerSnap = await tx.get(ledgerRef);

      if (!orderSnap.exists || orderSnap.data() == null) {
        throw Exception('الأوردر غير موجود');
      }

      final order = OnDemandOrderModel.fromJson(orderSnap.data()!, orderSnap.id);
      if (order.status == OnDemandOrderStatus.cancelled ||
          order.status == OnDemandOrderStatus.returned) {
        throw Exception('لا يمكن تأكيد أوردر ملغي أو مرتجع');
      }

      final now = DateTime.now();
      double finalWholesale = order.totalWholesaleCost;
      List<OnDemandOrderItemModel> updatedItems = order.items;

      if (updatedTotalWholesaleCost != null && updatedTotalWholesaleCost > 0) {
        finalWholesale = odRoundMoney(updatedTotalWholesaleCost);
        if (order.items.length == 1 && order.items.first.quantity > 0) {
          final item = order.items.first;
          updatedItems = [
            item.copyWith(
              actualUnitWholesaleCost:
              odRoundMoney(finalWholesale / item.quantity),
              supplierItemStatus: 'priceChanged',
              confirmedAt: now,
            ),
          ];
        }
      } else {
        updatedItems = order.items
            .map((i) => i.copyWith(
          supplierItemStatus: 'confirmed',
          confirmedAt: now,
        ))
            .toList();
      }

      final bool hasAssignedRunner = order.assignedRunnerId.isNotEmpty;
      final newStatus = hasAssignedRunner
          ? OnDemandOrderStatus.runnerAssigned
          : OnDemandOrderStatus.supplierConfirmed;

      final double recalculatedNetProfit = odRoundMoney(
        order.totalSellingAmount -
            finalWholesale -
            order.runnerExpense -
            order.shippingExpense -
            order.otherExpenses,
      );

      // 2. الكتابات
      tx.update(orderRef, {
        'status': newStatus.name,
        'items': updatedItems.map((i) => i.toJson()).toList(),
        'totalWholesaleCost': finalWholesale,
        'netProfit': recalculatedNetProfit,
        'supplierPendingPosted': true,
        'slaExpiresAt': null,
        'updatedAt': Timestamp.fromDate(now),
      });

      if (!ledgerSnap.exists) {
        if (supplierSnap.exists) {
          tx.update(supplierRef, {
            'totalOrdersConfirmed': FieldValue.increment(1),
            'pendingBalance': FieldValue.increment(finalWholesale),
            'updatedAt': Timestamp.fromDate(now),
          });
        }

        final supplierName = supplierSnap.exists && supplierSnap.data() != null
            ? (supplierSnap.data()!['name'] ?? order.activeSupplierName)
            .toString()
            : order.activeSupplierName;

        tx.set(
          ledgerRef,
          OnDemandLedgerModel(
            id: pendingLedgerId,
            entityType: OnDemandLedgerEntityType.supplier,
            entityId: supplierId,
            entityName: supplierName,
            txType: OnDemandLedgerTxType.supplierPendingAccrual,
            orderId: order.id,
            orderNumber: order.orderNumber,
            debit: 0.0,
            credit: finalWholesale,
            amount: finalWholesale,
            notes: 'تأكيد وحجز أوردر ${order.displayCode} ($confirmedBy)',
            createdBy: confirmedBy,
            timestamp: now,
          ).toJson(),
        );
      }
    });
  }

  // =======================================================
  // 4. التصعيد التلقائي لمورد بديل (بصمام أمان الهامش) + بروتوكول البديل الذكي
  // =======================================================

  Future<EscalationOutcome> handleSupplierUnavailableOrTimeout({
    required String orderId,
    required String failedSupplierId,
    bool isTimeout = false,
  }) async {
    final config = await _coreRepo.getConfig();
    final orderRef =
    _firestore.collection(OnDemandCollections.orders).doc(orderId);
    final failedSupplierRef = _firestore
        .collection(OnDemandCollections.suppliers)
        .doc(failedSupplierId);

    final orderSnapPre = await orderRef.get();
    if (!orderSnapPre.exists || orderSnapPre.data() == null) {
      throw Exception('الأوردر غير موجود');
    }
    final orderPre =
    OnDemandOrderModel.fromJson(orderSnapPre.data()!, orderSnapPre.id);
    if (orderPre.items.isEmpty) {
      throw Exception('الأوردر لا يحتوي على أصناف');
    }

    final primaryItem = orderPre.items.first;
    final product = await _coreRepo.getProductById(primaryItem.productId);

    final attempted = <String>{
      ...primaryItem.attemptedSupplierIds,
      failedSupplierId,
    }.toList();

    SupplierOfferModel? backupOffer;
    bool guardrailBlocked = false;

    if (product != null) {
      final allOtherOffers = product
          .rankedAvailableOffers(config, requireFreshTtl: false)
          .where((o) => !attempted.contains(o.supplierId))
          .toList();

      if (allOtherOffers.isNotEmpty) {
        final safeOffers = product.safeBackupOffers(
          config,
          excludeSupplierIds: attempted,
          customerSellingPrice: primaryItem.unitSellingPrice,
          runnerFee: primaryItem.quantity > 0
              ? (orderPre.runnerExpense / primaryItem.quantity)
              : 0.0,
        );
        if (safeOffers.isNotEmpty) {
          backupOffer = safeOffers.first;
        } else {
          guardrailBlocked = true;
        }
      }
    }

    List<OnDemandProductModel> rescueSuggestions = const [];
    if (backupOffer == null && product != null) {
      rescueSuggestions = await findSmartRescueAlternatives(
        unavailableProduct: product,
        config: config,
      );
    }

    final now = DateTime.now();

    await _firestore.runTransaction((tx) async {
      final orderSnap = await tx.get(orderRef);
      final failedSupSnap = await tx.get(failedSupplierRef);
      _DocSnap? backupSupSnap;
      if (backupOffer != null) {
        backupSupSnap = await tx.get(
          _firestore
              .collection(OnDemandCollections.suppliers)
              .doc(backupOffer.supplierId),
        );
      }

      if (!orderSnap.exists || orderSnap.data() == null) return;
      final order = OnDemandOrderModel.fromJson(orderSnap.data()!, orderSnap.id);

      if (failedSupSnap.exists) {
        tx.update(failedSupplierRef, {
          isTimeout ? 'totalOrdersTimedOut' : 'totalOrdersRejected':
          FieldValue.increment(1),
          'updatedAt': Timestamp.fromDate(now),
        });
      }

      if (backupOffer != null) {
        final chosenBackup = backupOffer;
        final newWholesaleTotal =
        odRoundMoney(chosenBackup.wholesalePrice * primaryItem.quantity);
        final updatedItems = order.items.map((item) {
          if (item.productId != primaryItem.productId) return item;
          return item.copyWith(
            supplierId: chosenBackup.supplierId,
            supplierName: chosenBackup.supplierName,
            unitWholesaleCost: chosenBackup.wholesalePrice,
            attemptedSupplierIds: [...attempted, chosenBackup.supplierId],
            supplierItemStatus: 'pending',
          );
        }).toList();

        String backupRunnerId = order.assignedRunnerId;
        String backupRunnerName = order.assignedRunnerName;
        if (backupSupSnap != null &&
            backupSupSnap.exists &&
            backupSupSnap.data() != null) {
          final bSup = OnDemandSupplierModel.fromJson(
            backupSupSnap.data()!,
            backupSupSnap.id,
          );
          if (bSup.assignedRunnerId.isNotEmpty) {
            backupRunnerId = bSup.assignedRunnerId;
            backupRunnerName = bSup.assignedRunnerName;
          }
          tx.update(backupSupSnap.reference, {
            'totalOrdersAssigned': FieldValue.increment(1),
            'updatedAt': Timestamp.fromDate(now),
          });
        }

        final newNetProfit = odRoundMoney(
          order.totalSellingAmount -
              newWholesaleTotal -
              order.runnerExpense -
              order.shippingExpense -
              order.otherExpenses,
        );

        tx.update(orderRef, {
          'status': OnDemandOrderStatus.escalatedToBackup.name,
          'items': updatedItems.map((i) => i.toJson()).toList(),
          'totalWholesaleCost': newWholesaleTotal,
          'netProfit': newNetProfit,
          'activeSupplierId': chosenBackup.supplierId,
          'activeSupplierName': chosenBackup.supplierName,
          'assignedRunnerId': backupRunnerId,
          'assignedRunnerName': backupRunnerName,
          'magicLinkToken': _generateMagicToken(),
          'slaExpiresAt': Timestamp.fromDate(
            now.add(Duration(minutes: config.supplierSlaMinutes)),
          ),
          'escalationCount': order.escalationCount + 1,
          'updatedAt': Timestamp.fromDate(now),
        });
      } else {
        tx.update(orderRef, {
          'status': OnDemandOrderStatus.rescueNeeded.name,
          'slaExpiresAt': null,
          'rescueSuggestedProductIds':
          rescueSuggestions.map((p) => p.id).toList(),
          'notes': guardrailBlocked
              ? '${order.notes}\n[صمام الأمان] يوجد مورد بديل لكن الهامش أقل من الحد الأدنى المسموح.'
              .trim()
              : order.notes,
          'updatedAt': Timestamp.fromDate(now),
        });
      }
    });

    if (!isTimeout && product != null) {
      final updatedOffers = product.supplierOffers.map((o) {
        if (o.supplierId == failedSupplierId) {
          return o.copyWith(isAvailable: false, lastSyncedAt: now);
        }
        return o;
      }).toList();
      await _coreRepo.upsertProduct(
        product.copyWith(supplierOffers: updatedOffers),
        config: config,
      );
    }

    return EscalationOutcome(
      escalatedToBackup: backupOffer != null,
      newSupplierId: backupOffer?.supplierId,
      newSupplierName: backupOffer?.supplierName,
      marginGuardrailBlocked: guardrailBlocked,
      smartRescueSuggestions: rescueSuggestions,
    );
  }

  /// بروتوكول البديل الذكي: يرشح أقرب منتجين متاحين فعلياً بنفس القسم وبفرق سعر <= 15%
  Future<List<OnDemandProductModel>> findSmartRescueAlternatives({
    required OnDemandProductModel unavailableProduct,
    required OnDemandConfigModel config,
    int limit = 2,
  }) async {
    final targetPrice = unavailableProduct.effectiveSellingPrice(config);
    final snap = await _firestore
        .collection(OnDemandCollections.products)
        .where('category', isEqualTo: unavailableProduct.category)
        .where('isArchived', isEqualTo: false)
        .where('isActive', isEqualTo: true)
        .get();

    final candidates = snap.docs
        .map((d) => OnDemandProductModel.fromJson(d.data(), d.id))
        .where((p) {
      if (p.id == unavailableProduct.id) return false;
      if (!p.isOrderable(config)) return false;
      final price = p.effectiveSellingPrice(config);
      if (targetPrice <= 0 || price <= 0) return true;
      final diffPercent = ((price - targetPrice).abs() / targetPrice) * 100.0;
      return diffPercent <= 15.0;
    }).toList();

    candidates.sort((a, b) {
      final diffA = (a.effectiveSellingPrice(config) - targetPrice).abs();
      final diffB = (b.effectiveSellingPrice(config) - targetPrice).abs();
      return diffA.compareTo(diffB);
    });

    return candidates.take(limit).toList();
  }

  // =======================================================
  // 5. مهام المندوب + الدفع من العهدة + بوابة التوثيق الإجبارية QC
  // =======================================================

  Future<void> assignRunnerToOrder({
    required String orderId,
    required OnDemandRunnerModel runner,
    double? customRunnerFee,
  }) async {
    final orderRef =
    _firestore.collection(OnDemandCollections.orders).doc(orderId);
    final fee = odRoundMoney(customRunnerFee ?? runner.defaultTaskFeeEgp);

    await _firestore.runTransaction((tx) async {
      final snap = await tx.get(orderRef);
      if (!snap.exists || snap.data() == null) {
        throw Exception('الأوردر غير موجود');
      }
      final order = OnDemandOrderModel.fromJson(snap.data()!, snap.id);
      final newNetProfit = odRoundMoney(
        order.totalSellingAmount -
            order.totalWholesaleCost -
            fee -
            order.shippingExpense -
            order.otherExpenses,
      );

      tx.update(orderRef, {
        'assignedRunnerId': runner.id,
        'assignedRunnerName': runner.name,
        'runnerExpense': fee,
        'netProfit': newNetProfit,
        'status': order.status == OnDemandOrderStatus.supplierConfirmed
            ? OnDemandOrderStatus.runnerAssigned.name
            : order.status.name,
        'updatedAt': Timestamp.fromDate(DateTime.now()),
      });
    });
  }

  /// تأكيد استلام المندوب من المورد (مع تسوية فورية للعهدة وحساب المورد لو دفع كاش)
  Future<void> markPickedUpFromSupplier({
    required String orderId,
    required bool runnerPaidSupplierCash,
    String createdBy = 'runner',
  }) async {
    final orderRef =
    _firestore.collection(OnDemandCollections.orders).doc(orderId);

    await _firestore.runTransaction((tx) async {
      final orderSnap = await tx.get(orderRef);
      if (!orderSnap.exists || orderSnap.data() == null) {
        throw Exception('الأوردر غير موجود');
      }
      final order = OnDemandOrderModel.fromJson(orderSnap.data()!, orderSnap.id);

      _DocRef? runnerRef;
      _DocSnap? runnerSnap;
      _DocRef? supplierRef;
      _DocSnap? supplierSnap;
      _DocRef? runnerCashLedgerRef;
      _DocSnap? runnerCashLedgerSnap;
      _DocRef? supCashLedgerRef;
      _DocSnap? supCashLedgerSnap;

      if (runnerPaidSupplierCash) {
        if (order.assignedRunnerId.isEmpty) {
          throw Exception('يجب إسناد مندوب للأوردر قبل خصم المبلغ من العهدة');
        }
        runnerRef = _firestore
            .collection(OnDemandCollections.runners)
            .doc(order.assignedRunnerId);
        runnerSnap = await tx.get(runnerRef);

        supplierRef = _firestore
            .collection(OnDemandCollections.suppliers)
            .doc(order.activeSupplierId);
        supplierSnap = await tx.get(supplierRef);

        runnerCashLedgerRef = _firestore
            .collection(OnDemandCollections.ledger)
            .doc(
          OnDemandLedgerModel.runnerCashOutId(
            order.id,
            order.assignedRunnerId,
          ),
        );
        runnerCashLedgerSnap = await tx.get(runnerCashLedgerRef);

        supCashLedgerRef = _firestore
            .collection(OnDemandCollections.ledger)
            .doc(
          OnDemandLedgerModel.supplierRunnerCashId(
            order.id,
            order.activeSupplierId,
          ),
        );
        supCashLedgerSnap = await tx.get(supCashLedgerRef);
      }

      final now = DateTime.now();

      tx.update(orderRef, {
        'status': OnDemandOrderStatus.pickedUpFromSupplier.name,
        'runnerPaidSupplierCash': runnerPaidSupplierCash,
        'supplierPayableReleased':
        runnerPaidSupplierCash ? true : order.supplierPayableReleased,
        'updatedAt': Timestamp.fromDate(now),
      });

      if (runnerPaidSupplierCash &&
          runnerCashLedgerRef != null &&
          runnerCashLedgerSnap != null &&
          !runnerCashLedgerSnap.exists) {
        final amount = order.totalWholesaleCost;

        if (runnerSnap != null && runnerSnap.exists && runnerRef != null) {
          tx.update(runnerRef, {
            'custodyBalance': FieldValue.increment(-amount),
            'updatedAt': Timestamp.fromDate(now),
          });
        }

        tx.set(
          runnerCashLedgerRef,
          OnDemandLedgerModel(
            id: runnerCashLedgerRef.id,
            entityType: OnDemandLedgerEntityType.runner,
            entityId: order.assignedRunnerId,
            entityName: order.assignedRunnerName,
            txType: OnDemandLedgerTxType.runnerSupplierCashOut,
            orderId: order.id,
            orderNumber: order.orderNumber,
            debit: 0.0,
            credit: amount,
            amount: amount,
            notes:
            'سداد كاش للمورد (${order.activeSupplierName}) لأوردر ${order.displayCode}',
            createdBy: createdBy,
            timestamp: now,
          ).toJson(),
        );

        if (supCashLedgerRef != null &&
            supCashLedgerSnap != null &&
            !supCashLedgerSnap.exists) {
          if (supplierSnap != null &&
              supplierSnap.exists &&
              supplierRef != null) {
            final OnDemandJsonMap supUpdate = {
              'totalPaidHistorically': FieldValue.increment(amount),
              'updatedAt': Timestamp.fromDate(now),
            };
            if (order.supplierPendingPosted) {
              supUpdate['pendingBalance'] = FieldValue.increment(-amount);
            }
            tx.update(supplierRef, supUpdate);
          }

          tx.set(
            supCashLedgerRef,
            OnDemandLedgerModel(
              id: supCashLedgerRef.id,
              entityType: OnDemandLedgerEntityType.supplier,
              entityId: order.activeSupplierId,
              entityName: order.activeSupplierName,
              txType: OnDemandLedgerTxType.supplierDirectCashByRunner,
              orderId: order.id,
              orderNumber: order.orderNumber,
              debit: amount,
              credit: 0.0,
              amount: amount,
              notes:
              'تم السداد كاش عبر المندوب (${order.assignedRunnerName}) لأوردر ${order.displayCode}',
              createdBy: createdBy,
              timestamp: now,
            ).toJson(),
          );
        }
      }
    });
  }

  /// بوابة التوثيق الإجبارية قبل التغليف والشحن (Mandatory QC Photo Gate)
  Future<void> submitMandatoryQcPhotoAndShip({
    required String orderId,
    required String qcPhotoUrl,
    required String waybillNumber,
    required String shippingCompanyName,
    double shippingExpense = 0.0,
    String createdBy = 'runner',
  }) async {
    if (qcPhotoUrl.trim().isEmpty) {
      throw Exception(
        'ممنوع الشحن قبل رفع صورة توثيق الجودة والتغليف مع البوليصة (بوابة الأمان الإجبارية)',
      );
    }

    final orderRef =
    _firestore.collection(OnDemandCollections.orders).doc(orderId);

    await _firestore.runTransaction((tx) async {
      final orderSnap = await tx.get(orderRef);
      if (!orderSnap.exists || orderSnap.data() == null) {
        throw Exception('الأوردر غير موجود');
      }
      final order = OnDemandOrderModel.fromJson(orderSnap.data()!, orderSnap.id);

      _DocRef? runnerRef;
      _DocSnap? runnerSnap;
      _DocRef? runnerFeeLedgerRef;
      _DocSnap? runnerFeeLedgerSnap;

      if (order.assignedRunnerId.isNotEmpty) {
        runnerRef = _firestore
            .collection(OnDemandCollections.runners)
            .doc(order.assignedRunnerId);
        runnerSnap = await tx.get(runnerRef);

        runnerFeeLedgerRef = _firestore
            .collection(OnDemandCollections.ledger)
            .doc(
          OnDemandLedgerModel.runnerFeeId(order.id, order.assignedRunnerId),
        );
        runnerFeeLedgerSnap = await tx.get(runnerFeeLedgerRef);
      }

      final now = DateTime.now();
      final effectiveShipping = shippingExpense > 0
          ? odRoundMoney(shippingExpense)
          : order.shippingExpense;
      final newNetProfit = odRoundMoney(
        order.totalSellingAmount -
            order.totalWholesaleCost -
            order.runnerExpense -
            effectiveShipping -
            order.otherExpenses,
      );

      tx.update(orderRef, {
        'status': OnDemandOrderStatus.shipped.name,
        'qcPhotoUrl': qcPhotoUrl.trim(),
        'qcPhotoCapturedAt': Timestamp.fromDate(now),
        'waybillNumber': waybillNumber.trim(),
        'shippingCompanyName': shippingCompanyName.trim(),
        'shippingExpense': effectiveShipping,
        'netProfit': newNetProfit,
        'runnerFeePosted': order.assignedRunnerId.isNotEmpty,
        'updatedAt': Timestamp.fromDate(now),
      });

      if (runnerRef != null &&
          runnerSnap != null &&
          runnerSnap.exists &&
          runnerFeeLedgerRef != null &&
          runnerFeeLedgerSnap != null &&
          !runnerFeeLedgerSnap.exists) {
        tx.update(runnerRef, {
          'totalFeesEarned': FieldValue.increment(order.runnerExpense),
          'completedTasksCount': FieldValue.increment(1),
          'qcPhotosVerifiedCount': FieldValue.increment(1),
          'updatedAt': Timestamp.fromDate(now),
        });

        if (order.runnerExpense > 0) {
          tx.set(
            runnerFeeLedgerRef,
            OnDemandLedgerModel(
              id: runnerFeeLedgerRef.id,
              entityType: OnDemandLedgerEntityType.runner,
              entityId: order.assignedRunnerId,
              entityName: order.assignedRunnerName,
              txType: OnDemandLedgerTxType.runnerFeeAccrual,
              orderId: order.id,
              orderNumber: order.orderNumber,
              debit: 0.0,
              credit: order.runnerExpense,
              amount: order.runnerExpense,
              notes: 'أتعاب استلام وتغليف وتوثيق جودة لأوردر ${order.displayCode}',
              createdBy: createdBy,
              timestamp: now,
            ).toJson(),
          );
        }
      }
    });
  }

  // =======================================================
  // 6. إتمام التسليم للعميل (إفراج المستحق + إثبات الربح + مختبر 80/20)
  // =======================================================

  Future<void> markOrderDelivered({
    required String orderId,
    String createdBy = 'admin',
  }) async {
    final orderRef =
    _firestore.collection(OnDemandCollections.orders).doc(orderId);
    final profitLedgerId = OnDemandLedgerModel.orderProfitId(orderId);
    final profitLedgerRef =
    _firestore.collection(OnDemandCollections.ledger).doc(profitLedgerId);

    await _firestore.runTransaction((tx) async {
      // 1. جميع القراءات أولاً
      final orderSnap = await tx.get(orderRef);
      final profitLedgerSnap = await tx.get(profitLedgerRef);

      if (!orderSnap.exists || orderSnap.data() == null) {
        throw Exception('الأوردر غير موجود');
      }

      final order = OnDemandOrderModel.fromJson(orderSnap.data()!, orderSnap.id);
      if (order.status == OnDemandOrderStatus.delivered) return;
      if (order.status == OnDemandOrderStatus.cancelled ||
          order.status == OnDemandOrderStatus.returned) {
        throw Exception('لا يمكن تسليم أوردر ملغي أو مرتجع');
      }

      _DocRef? supplierRef;
      _DocSnap? supplierSnap;
      _DocRef? payableLedgerRef;
      _DocSnap? payableLedgerSnap;

      if (!order.runnerPaidSupplierCash &&
          !order.supplierPayableReleased &&
          order.activeSupplierId.isNotEmpty) {
        supplierRef = _firestore
            .collection(OnDemandCollections.suppliers)
            .doc(order.activeSupplierId);
        supplierSnap = await tx.get(supplierRef);

        payableLedgerRef = _firestore
            .collection(OnDemandCollections.ledger)
            .doc(
          OnDemandLedgerModel.supplierPayableReleaseId(
            order.id,
            order.activeSupplierId,
          ),
        );
        payableLedgerSnap = await tx.get(payableLedgerRef);
      }

      final Map<String, _DocSnap> productSnaps = {};
      for (final item in order.items) {
        if (item.productId.isEmpty || productSnaps.containsKey(item.productId)) {
          continue;
        }
        productSnaps[item.productId] = await tx.get(
          _firestore
              .collection(OnDemandCollections.products)
              .doc(item.productId),
        );
      }

      final now = DateTime.now();

      // 2. الكتابات الذرية
      tx.update(orderRef, {
        'status': OnDemandOrderStatus.delivered.name,
        'supplierPayableReleased': true,
        'profitPostedToLedger': true,
        'deliveredAt': Timestamp.fromDate(now),
        'updatedAt': Timestamp.fromDate(now),
      });

      if (supplierRef != null &&
          supplierSnap != null &&
          supplierSnap.exists &&
          payableLedgerRef != null &&
          payableLedgerSnap != null &&
          !payableLedgerSnap.exists) {
        final amount = order.totalWholesaleCost;
        final OnDemandJsonMap supUpdate = {
          'payableBalance': FieldValue.increment(amount),
          'updatedAt': Timestamp.fromDate(now),
        };
        if (order.supplierPendingPosted) {
          supUpdate['pendingBalance'] = FieldValue.increment(-amount);
        }
        tx.update(supplierRef, supUpdate);

        tx.set(
          payableLedgerRef,
          OnDemandLedgerModel(
            id: payableLedgerRef.id,
            entityType: OnDemandLedgerEntityType.supplier,
            entityId: order.activeSupplierId,
            entityName: order.activeSupplierName,
            txType: OnDemandLedgerTxType.supplierPayableRelease,
            orderId: order.id,
            orderNumber: order.orderNumber,
            debit: 0.0,
            credit: amount,
            amount: amount,
            notes:
            'إفراج مستحق المورد لواجب السداد بعد تسليم أوردر ${order.displayCode}',
            createdBy: createdBy,
            timestamp: now,
          ).toJson(),
        );
      }

      if (!profitLedgerSnap.exists) {
        tx.set(
          profitLedgerRef,
          OnDemandLedgerModel(
            id: profitLedgerId,
            entityType: OnDemandLedgerEntityType.profit,
            entityId: 'on_demand_store',
            entityName: 'أرباح التوريد عند الطلب',
            txType: OnDemandLedgerTxType.orderProfitRecognition,
            orderId: order.id,
            orderNumber: order.orderNumber,
            debit: order.netProfit < 0 ? order.netProfit.abs() : 0.0,
            credit: order.netProfit >= 0 ? order.netProfit : 0.0,
            amount: order.netProfit,
            notes:
            'صافي ربح أوردر ${order.displayCode} (بيع: ${order.totalSellingAmount} - جملة: ${order.totalWholesaleCost} - مصاريف: ${odRoundMoney(order.runnerExpense + order.shippingExpense + order.otherExpenses)})',
            createdBy: createdBy,
            timestamp: now,
          ).toJson(),
        );
      }

      final buyerKey = order.userId.isNotEmpty && order.userId != 'guest'
          ? order.userId
          : (order.customerPhone.isNotEmpty ? order.customerPhone : order.id);

      for (final item in order.items) {
        final pSnap = productSnaps[item.productId];
        if (pSnap == null || !pSnap.exists || pSnap.data() == null) continue;
        final product = OnDemandProductModel.fromJson(pSnap.data()!, pSnap.id);

        final buyers = Set<String>.from(product.uniqueBuyerIds)..add(buyerKey);
        final itemShareRatio = order.subtotalSelling > 0
            ? (item.lineSellingTotal / order.subtotalSelling)
            : 1.0;
        final itemProfitContribution =
        odRoundMoney(order.netProfit * itemShareRatio);

        tx.update(pSnap.reference, {
          'totalSoldUnits': product.totalSoldUnits + item.quantity,
          'uniqueBuyerIds': buyers.toList(),
          'totalNetProfitGenerated': odRoundMoney(
            product.totalNetProfitGenerated + itemProfitContribution,
          ),
          'updatedAt': Timestamp.fromDate(now),
        });
      }
    });
  }

  // =======================================================
  // 7. الإلغاء أو المرتجع بقيود عكسية كاملة (صفر أخطاء محاسبية)
  // =======================================================

  Future<void> cancelOrReturnOrder({
    required String orderId,
    required bool isReturn,
    required String reason,
    bool refundCashToRunnerCustody = false,
    String createdBy = 'admin',
  }) async {
    final orderRef =
    _firestore.collection(OnDemandCollections.orders).doc(orderId);

    await _firestore.runTransaction((tx) async {
      // 1. جميع القراءات أولاً
      final orderSnap = await tx.get(orderRef);
      if (!orderSnap.exists || orderSnap.data() == null) {
        throw Exception('الأوردر غير موجود');
      }
      final order = OnDemandOrderModel.fromJson(orderSnap.data()!, orderSnap.id);

      if (order.status == OnDemandOrderStatus.cancelled ||
          order.status == OnDemandOrderStatus.returned) {
        return;
      }

      _DocRef? supplierRef;
      _DocSnap? supplierSnap;
      if (order.activeSupplierId.isNotEmpty) {
        supplierRef = _firestore
            .collection(OnDemandCollections.suppliers)
            .doc(order.activeSupplierId);
        supplierSnap = await tx.get(supplierRef);
      }

      _DocRef? runnerRef;
      _DocSnap? runnerSnap;
      _DocRef? cashRevRef;
      _DocSnap? cashRevSnap;
      if (refundCashToRunnerCustody && order.assignedRunnerId.isNotEmpty) {
        runnerRef = _firestore
            .collection(OnDemandCollections.runners)
            .doc(order.assignedRunnerId);
        runnerSnap = await tx.get(runnerRef);

        final cashRevId = OnDemandLedgerModel.reversalId(
          OnDemandLedgerModel.runnerCashOutId(order.id, order.assignedRunnerId),
        );
        cashRevRef =
            _firestore.collection(OnDemandCollections.ledger).doc(cashRevId);
        cashRevSnap = await tx.get(cashRevRef);
      }

      final supRevId = OnDemandLedgerModel.reversalId(
        OnDemandLedgerModel.supplierPendingId(order.id, order.activeSupplierId),
      );
      final supRevRef =
      _firestore.collection(OnDemandCollections.ledger).doc(supRevId);
      final supRevSnap = await tx.get(supRevRef);

      final profitRevId = OnDemandLedgerModel.reversalId(
        OnDemandLedgerModel.orderProfitId(order.id),
      );
      final profitRevRef =
      _firestore.collection(OnDemandCollections.ledger).doc(profitRevId);
      final profitRevSnap = await tx.get(profitRevRef);

      final Map<String, _DocSnap> productSnaps = {};
      for (final item in order.items) {
        if (item.productId.isEmpty || productSnaps.containsKey(item.productId)) {
          continue;
        }
        productSnaps[item.productId] = await tx.get(
          _firestore
              .collection(OnDemandCollections.products)
              .doc(item.productId),
        );
      }

      final now = DateTime.now();

      // 2. الكتابات العكسية الذرية
      tx.update(orderRef, {
        'status': isReturn
            ? OnDemandOrderStatus.returned.name
            : OnDemandOrderStatus.cancelled.name,
        'slaExpiresAt': null,
        'notes': reason.trim().isEmpty
            ? order.notes
            : '${order.notes}\n[${isReturn ? "مرتجع" : "إلغاء"}] $reason'.trim(),
        'updatedAt': Timestamp.fromDate(now),
      });

      if (order.supplierPendingPosted &&
          !order.runnerPaidSupplierCash &&
          !supRevSnap.exists) {
        final amount = order.totalWholesaleCost;
        if (supplierRef != null && supplierSnap != null && supplierSnap.exists) {
          tx.update(supplierRef, {
            order.supplierPayableReleased ? 'payableBalance' : 'pendingBalance':
            FieldValue.increment(-amount),
            'updatedAt': Timestamp.fromDate(now),
          });
        }

        tx.set(
          supRevRef,
          OnDemandLedgerModel(
            id: supRevId,
            entityType: OnDemandLedgerEntityType.supplier,
            entityId: order.activeSupplierId,
            entityName: order.activeSupplierName,
            txType: OnDemandLedgerTxType.supplierReturnReversal,
            orderId: order.id,
            orderNumber: order.orderNumber,
            debit: amount,
            credit: 0.0,
            amount: amount,
            isReversal: true,
            reversesEntryId: OnDemandLedgerModel.supplierPendingId(
              order.id,
              order.activeSupplierId,
            ),
            notes:
            'قيد عكسي (${isReturn ? "مرتجع" : "إلغاء"}) أوردر ${order.displayCode}: $reason',
            createdBy: createdBy,
            timestamp: now,
          ).toJson(),
        );
      }

      if (refundCashToRunnerCustody &&
          order.runnerPaidSupplierCash &&
          runnerRef != null &&
          runnerSnap != null &&
          runnerSnap.exists &&
          cashRevRef != null &&
          cashRevSnap != null &&
          !cashRevSnap.exists) {
        tx.update(runnerRef, {
          'custodyBalance': FieldValue.increment(order.totalWholesaleCost),
          'updatedAt': Timestamp.fromDate(now),
        });
        tx.set(
          cashRevRef,
          OnDemandLedgerModel(
            id: cashRevRef.id,
            entityType: OnDemandLedgerEntityType.runner,
            entityId: order.assignedRunnerId,
            entityName: order.assignedRunnerName,
            txType: OnDemandLedgerTxType.runnerCustodyAdvance,
            orderId: order.id,
            orderNumber: order.orderNumber,
            debit: order.totalWholesaleCost,
            credit: 0.0,
            amount: order.totalWholesaleCost,
            isReversal: true,
            reversesEntryId: OnDemandLedgerModel.runnerCashOutId(
              order.id,
              order.assignedRunnerId,
            ),
            notes:
            'استرداد قيمة البضاعة من المورد إلى عهدة المندوب (${order.displayCode})',
            createdBy: createdBy,
            timestamp: now,
          ).toJson(),
        );
      }

      if (order.profitPostedToLedger && !profitRevSnap.exists) {
        tx.set(
          profitRevRef,
          OnDemandLedgerModel(
            id: profitRevId,
            entityType: OnDemandLedgerEntityType.profit,
            entityId: 'on_demand_store',
            entityName: 'أرباح التوريد عند الطلب',
            txType: OnDemandLedgerTxType.orderProfitReversal,
            orderId: order.id,
            orderNumber: order.orderNumber,
            debit: order.netProfit >= 0 ? order.netProfit : 0.0,
            credit: order.netProfit < 0 ? order.netProfit.abs() : 0.0,
            amount: -order.netProfit,
            isReversal: true,
            reversesEntryId: OnDemandLedgerModel.orderProfitId(order.id),
            notes: 'قيد عكسي لربح أوردر مرتجع ${order.displayCode}: $reason',
            createdBy: createdBy,
            timestamp: now,
          ).toJson(),
        );
      }

      for (final item in order.items) {
        final pSnap = productSnaps[item.productId];
        if (pSnap == null || !pSnap.exists || pSnap.data() == null) continue;
        final product = OnDemandProductModel.fromJson(pSnap.data()!, pSnap.id);

        final OnDemandJsonMap pUpdate = {
          'updatedAt': Timestamp.fromDate(now),
        };

        if (isReturn) {
          pUpdate['totalReturnedUnits'] =
              product.totalReturnedUnits + item.quantity;
        }

        if (item.isConsignment) {
          final restoredOffers = product.supplierOffers.map((o) {
            if (o.supplierId == item.supplierId) {
              return o.copyWith(consignmentQty: o.consignmentQty + item.quantity);
            }
            return o;
          }).toList();
          pUpdate['supplierOffers'] =
              restoredOffers.map((o) => o.toJson()).toList();
        }

        tx.update(pSnap.reference, pUpdate);
      }
    });
  }

  // =======================================================
  // 8. ملخص الأرباح للفترة (يغذي شاشة Master P&L وتوزيع الشراكة)
  // =======================================================

  Future<OnDemandProfitSummary> calculateProfitSummaryForPeriod({
    required DateTime startDate,
    required DateTime endDate,
  }) async {
    final start = DateTime(startDate.year, startDate.month, startDate.day);
    final end = DateTime(endDate.year, endDate.month, endDate.day, 23, 59, 59);

    final ordersSnap =
    await _firestore.collection(OnDemandCollections.orders).get();

    double totalSales = 0.0;
    double totalWholesale = 0.0;
    double totalRunner = 0.0;
    double totalShipping = 0.0;
    double totalOther = 0.0;
    double netProfit = 0.0;
    int deliveredCount = 0;
    int returnedCount = 0;
    int activeCount = 0;

    for (final doc in ordersSnap.docs) {
      final order = OnDemandOrderModel.fromJson(doc.data(), doc.id);
      final refDate = order.deliveredAt ?? order.createdAt;
      if (refDate.isBefore(start) || refDate.isAfter(end)) continue;

      if (order.status == OnDemandOrderStatus.delivered) {
        deliveredCount++;
        totalSales = odRoundMoney(totalSales + order.totalSellingAmount);
        totalWholesale = odRoundMoney(totalWholesale + order.totalWholesaleCost);
        totalRunner = odRoundMoney(totalRunner + order.runnerExpense);
        totalShipping = odRoundMoney(totalShipping + order.shippingExpense);
        totalOther = odRoundMoney(totalOther + order.otherExpenses);
        netProfit = odRoundMoney(netProfit + order.netProfit);
      } else if (order.status == OnDemandOrderStatus.returned) {
        returnedCount++;
      } else if (order.status != OnDemandOrderStatus.cancelled) {
        activeCount++;
      }
    }

    return OnDemandProfitSummary(
      totalSales: totalSales,
      totalWholesaleCost: totalWholesale,
      totalRunnerExpenses: totalRunner,
      totalShippingExpenses: totalShipping,
      totalOtherExpenses: totalOther,
      netProfit: netProfit,
      deliveredOrdersCount: deliveredCount,
      returnedOrdersCount: returnedCount,
      activeOrdersCount: activeCount,
    );
  }
}