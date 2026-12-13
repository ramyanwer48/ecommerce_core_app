import 'package:cloud_firestore/cloud_firestore.dart';
import '../models/coupon_model.dart';

typedef JsonMap = Map<String, dynamic>;
typedef CheckoutStringList = List<String>;
typedef CheckoutDynamicList = List<dynamic>;

/// نتيجة التحقق الحي من السعر والتوفر قبل تأكيد الطلب
class LiveCartValidationResult {
  final bool isValid;
  final CheckoutStringList outOfStockMessages;
  final CheckoutStringList priceChangedMessages;
  final Map<String, double> updatedPricesByProductId;

  const LiveCartValidationResult({
    required this.isValid,
    this.outOfStockMessages = const [],
    this.priceChangedMessages = const [],
    this.updatedPricesByProductId = const {},
  });

  bool get hasPriceChanges => priceChangedMessages.isNotEmpty;
  bool get hasStockIssues => outOfStockMessages.isNotEmpty;
}

/// نتيجة التوزيع النسبي للكوبون والشحن في السلة المختلطة (مخزون + توريد)
class MixedCartAllocation {
  final double stockDiscountShare;
  final double onDemandDiscountShare;
  final double stockShippingShare;
  final double onDemandShippingShare;

  const MixedCartAllocation({
    required this.stockDiscountShare,
    required this.onDemandDiscountShare,
    required this.stockShippingShare,
    required this.onDemandShippingShare,
  });
}

class CheckoutRepo {
  final FirebaseFirestore _firestore = FirebaseFirestore.instance;

  static double _toDoubleStatic(dynamic value) {
    if (value == null) return 0.0;
    if (value is num) return value.toDouble();
    return double.tryParse(value.toString().trim()) ?? 0.0;
  }

  static int _toIntStatic(dynamic value) {
    if (value == null) return 0;
    if (value is num) return value.toInt();
    return int.tryParse(value.toString().trim()) ?? 0;
  }

  static double _roundMoneyStatic(double value) {
    if (!value.isFinite) return 0.0;
    return (value * 100).round() / 100.0;
  }

  double _toDouble(dynamic value) => _toDoubleStatic(value);
  int _toInt(dynamic value) => _toIntStatic(value);
  double _roundMoney(double value) => _roundMoneyStatic(value);

  static bool isElectronicTransferMethod(String paymentMethod) {
    final String lower = paymentMethod.toLowerCase();
    return lower.contains('instapay') ||
        lower.contains('إنستا') ||
        lower.contains('انستا') ||
        lower.contains('wallet') ||
        lower.contains('محفظ') ||
        lower.contains('vodafone') ||
        lower.contains('فودافون') ||
        lower.contains('bank') ||
        lower.contains('تحويل') ||
        lower.contains('بنك');
  }

  static bool isCodPaymentMethod(String paymentMethod) {
    final String lower = paymentMethod.toLowerCase();
    return lower.contains('cash') ||
        lower.contains('cod') ||
        lower.contains('كاش') ||
        lower.contains('استلام') ||
        lower.contains('نقد');
  }

  /// توزيع الكوبون والشحن نسبياً بين مسار المخزون ومسار التوريد في السلة المختلطة
  static MixedCartAllocation calculateMixedCartAllocation({
    required double stockSubtotal,
    required double onDemandSubtotal,
    required double totalCouponDiscount,
    required double totalShippingFee,
    bool combineShipments = true,
    double extraSplitShippingFee = 0.0,
  }) {
    final double cleanStockSub =
    stockSubtotal < 0 ? 0.0 : _roundMoneyStatic(stockSubtotal);
    final double cleanOdSub =
    onDemandSubtotal < 0 ? 0.0 : _roundMoneyStatic(onDemandSubtotal);
    final double combinedSub = _roundMoneyStatic(cleanStockSub + cleanOdSub);

    final double cleanDiscount = totalCouponDiscount < 0
        ? 0.0
        : _roundMoneyStatic(totalCouponDiscount);
    final double cleanShipping =
    totalShippingFee < 0 ? 0.0 : _roundMoneyStatic(totalShippingFee);
    final double cleanExtraSplit = extraSplitShippingFee < 0
        ? 0.0
        : _roundMoneyStatic(extraSplitShippingFee);

    if (combinedSub <= 0) {
      return MixedCartAllocation(
        stockDiscountShare: cleanDiscount,
        onDemandDiscountShare: 0.0,
        stockShippingShare: cleanShipping,
        onDemandShippingShare: combineShipments ? 0.0 : cleanExtraSplit,
      );
    }

    final double stockRatio = cleanStockSub / combinedSub;
    final double stockDiscount =
    _roundMoneyStatic(cleanDiscount * stockRatio);
    final double onDemandDiscount = _roundMoneyStatic(
      (cleanDiscount - stockDiscount).clamp(0.0, cleanDiscount).toDouble(),
    );

    if (!combineShipments) {
      return MixedCartAllocation(
        stockDiscountShare: stockDiscount,
        onDemandDiscountShare: onDemandDiscount,
        stockShippingShare: cleanShipping,
        onDemandShippingShare: cleanExtraSplit,
      );
    }

    final double stockShipping =
    _roundMoneyStatic(cleanShipping * stockRatio);
    final double onDemandShipping = _roundMoneyStatic(
      (cleanShipping - stockShipping).clamp(0.0, cleanShipping).toDouble(),
    );

    return MixedCartAllocation(
      stockDiscountShare: stockDiscount,
      onDemandDiscountShare: onDemandDiscount,
      stockShippingShare: stockShipping,
      onDemandShippingShare: onDemandShipping,
    );
  }

  /// إعادة التحقق الحي من السعر والتوفر لحظة تأكيد الطلب
  Future<LiveCartValidationResult> validateCartLivePricesAndStock({
    required List<JsonMap> cartItems,
    bool isArabic = true,
  }) async {
    final CheckoutStringList stockErrors = [];
    final CheckoutStringList priceErrors = [];
    final Map<String, double> updatedPrices = {};

    for (final item in cartItems) {
      final String productId = (item['productId'] ?? item['id'] ?? '')
          .toString()
          .trim();
      final int requestedQuantity = _toInt(item['quantity']);
      final double cartUnitPrice = _roundMoney(_toDouble(item['price']));
      final String fallbackName =
      (item['name'] ?? (isArabic ? 'منتج' : 'Product')).toString();

      if (productId.isEmpty || requestedQuantity <= 0) continue;

      final DocumentSnapshot snap =
      await _firestore.collection('products').doc(productId).get();
      if (!snap.exists || snap.data() is! Map) {
        stockErrors.add(
          isArabic
              ? 'المنتج "$fallbackName" لم يعد متوفراً في المتجر.'
              : 'Product "$fallbackName" is no longer available.',
        );
        continue;
      }

      final JsonMap data = JsonMap.from(snap.data() as Map);
      final String liveName = (data['name'] ?? fallbackName).toString();
      final int liveStock = _toInt(data['stockQuantity']);

      int batchesStock = 0;
      final Object? rawBatches = data['batches'];
      if (rawBatches is List && rawBatches.isNotEmpty) {
        for (final batch in rawBatches) {
          if (batch is Map) {
            batchesStock += _toInt(batch['quantity']);
          }
        }
      } else {
        batchesStock = liveStock;
      }

      final int effectiveAvailable =
      liveStock < batchesStock ? liveStock : batchesStock;

      if (effectiveAvailable < requestedQuantity) {
        stockErrors.add(
          isArabic
              ? 'الكمية المتاحة من "$liveName" حالياً ($effectiveAvailable) أقل من المطلوب ($requestedQuantity).'
              : 'Available stock for "$liveName" ($effectiveAvailable) is less than requested ($requestedQuantity).',
        );
      }

      final double regularPrice = _roundMoney(_toDouble(data['price']));
      final double discountPrice =
      _roundMoney(_toDouble(data['discountPrice']));
      final double liveUnitPrice =
      (discountPrice > 0 && discountPrice < regularPrice)
          ? discountPrice
          : regularPrice;

      if (liveUnitPrice > 0 &&
          cartUnitPrice > 0 &&
          (liveUnitPrice - cartUnitPrice).abs() > 0.5) {
        updatedPrices[productId] = liveUnitPrice;
        priceErrors.add(
          isArabic
              ? 'تغيّر سعر "$liveName" من ${cartUnitPrice.toStringAsFixed(0)} إلى ${liveUnitPrice.toStringAsFixed(0)} ج.م.'
              : 'Price of "$liveName" changed from ${cartUnitPrice.toStringAsFixed(0)} to ${liveUnitPrice.toStringAsFixed(0)} EGP.',
        );
      }
    }

    return LiveCartValidationResult(
      isValid: stockErrors.isEmpty && priceErrors.isEmpty,
      outOfStockMessages: stockErrors,
      priceChangedMessages: priceErrors,
      updatedPricesByProductId: updatedPrices,
    );
  }

  /// التحقق من الكوبون (تشمل الصلاحية ونطاق النسبة وحد الاستخدام + حماية منع الدمج مع العروض)
  Future<CouponModel?> validateCoupon(
      String code, {
        bool hasBundleOrOfferItems = false,
        bool blockCouponWithOffers = false,
      }) async {
    final String cleanCode = code.trim();
    if (cleanCode.isEmpty) return null;

    if (blockCouponWithOffers && hasBundleOrOfferItems) {
      throw Exception('لا يمكن استخدام كوبون الخصم مع منتجات العروض المجمّعة.');
    }

    final snapshot = await _firestore
        .collection('coupons')
        .where('code', isEqualTo: cleanCode)
        .where('isActive', isEqualTo: true)
        .get();

    if (snapshot.docs.isNotEmpty) {
      final CouponModel coupon = CouponModel.fromJson(
        snapshot.docs.first.data(),
        snapshot.docs.first.id,
      );
      return coupon.isValid ? coupon : null;
    }
    return null;
  }

  /// إنشاء الطلب بنظام الدفعات (FIFO) داخل Transaction + السلة المختلطة + العربون + التحويل المعلّق + السيريال
  Future<String> placeOrderWithFIFO({
    required String userId,
    required List<JsonMap> cartItems,
    required double subtotal,
    required double discountAmount,
    required double totalSellingAmount,
    required JsonMap shippingAddress,
    required String paymentMethod,
    required String orderType, // pos أو online
    required String status, // Delivered أو Pending
    double earnedCashback = 0.0,
    double usedCashback = 0.0,
    bool hasOnDemandCompanion = false,
    bool combineWithOnDemandShipment = true,
    double extraSplitShippingFee = 0.0,
    String idempotencyKey = '',
    double shippingFeeCharged = 0.0,
    double actualShippingCost = 0.0,
    double depositAmount = 0.0,
    String depositPaymentMethod = '',
    String depositReference = '',
    String transferReceiptUrl = '',
    bool transferVerified = false,
    double paymentCommission = 0.0,
    String sourceTrack = '',
    String couponCode = '',
    bool isOfferBundleOrder = false,
    CheckoutStringList serialNumbers = const [],
    bool enforceLivePriceCheck = false,
  }) async {
    final String cleanIdempotencyKey = idempotencyKey.trim();
    if (cleanIdempotencyKey.isNotEmpty && userId.isNotEmpty && userId != 'guest') {
      final existingSnap = await _firestore
          .collection('orders')
          .where('userId', isEqualTo: userId)
          .where('idempotencyKey', isEqualTo: cleanIdempotencyKey)
          .limit(1)
          .get();
      if (existingSnap.docs.isNotEmpty) {
        return existingSnap.docs.first.id;
      }
    }

    final DocumentReference orderRef = _firestore.collection('orders').doc();
    final DocumentReference counterRef =
    _firestore.collection('system').doc('orders_counter');
    final bool hasRegisteredUser = userId != 'guest' && userId.isNotEmpty;
    final DocumentReference? userRef =
    hasRegisteredUser ? _firestore.collection('users').doc(userId) : null;

    final double cleanSubtotal = _roundMoney(subtotal);
    final double cleanDiscount = _roundMoney(
      discountAmount.clamp(0.0, double.infinity).toDouble(),
    );
    final double cleanTotalSelling = _roundMoney(totalSellingAmount);
    final double cleanEarnedCashback = _roundMoney(earnedCashback);
    final double cleanUsedCashback = _roundMoney(usedCashback);
    final double cleanExtraSplitFee = _roundMoney(extraSplitShippingFee);
    final double cleanShippingFee = _roundMoney(
      shippingFeeCharged < 0 ? 0.0 : shippingFeeCharged,
    );
    final double cleanActualShipping = _roundMoney(
      actualShippingCost < 0 ? 0.0 : actualShippingCost,
    );
    final double cleanDeposit = _roundMoney(
      depositAmount.clamp(0.0, cleanTotalSelling).toDouble(),
    );
    final double cleanCommission = _roundMoney(
      paymentCommission < 0 ? 0.0 : paymentCommission,
    );

    final String resolvedSourceTrack = sourceTrack.trim().isNotEmpty
        ? sourceTrack.trim()
        : (hasOnDemandCompanion
        ? 'mixed_cart'
        : (orderType == 'pos' ? 'pos_owned_stock' : 'owned_stock'));

    final bool isElectronicTransfer = isElectronicTransferMethod(paymentMethod);
    final bool isCod = isCodPaymentMethod(paymentMethod);

    final bool effectiveTransferVerified = orderType == 'pos'
        ? true
        : (transferVerified || (!isElectronicTransfer && cleanDeposit <= 0));

    final String effectiveTransferStatus = orderType == 'pos'
        ? 'verified'
        : (effectiveTransferVerified
        ? ((isElectronicTransfer || cleanDeposit > 0)
        ? 'verified'
        : 'not_required')
        : 'pending_admin_verification');

    final double remainingCodAmount = isCod
        ? _roundMoney(
      (cleanTotalSelling - cleanDeposit)
          .clamp(0.0, double.infinity)
          .toDouble(),
    )
        : 0.0;

    final String effectiveOrderStatus =
    (orderType == 'online' && !effectiveTransferVerified && status == 'Pending')
        ? 'Pending Transfer Review'
        : status;

    await _firestore.runTransaction((transaction) async {
      // 1. جميع عمليات القراءة أولاً
      final DocumentSnapshot counterSnap = await transaction.get(counterRef);

      DocumentSnapshot? userSnap;
      if (userRef != null &&
          (cleanUsedCashback > 0 ||
              (orderType == 'pos' && cleanEarnedCashback > 0))) {
        userSnap = await transaction.get(userRef);
      }

      final Map<String, DocumentSnapshot> productSnapsById = {};
      for (final item in cartItems) {
        final String productId = item['productId']?.toString() ?? '';
        if (productId.isEmpty) {
          throw Exception('بيانات أحد المنتجات في السلة غير مكتملة');
        }
        if (productSnapsById.containsKey(productId)) continue;

        final DocumentReference docRef =
        _firestore.collection('products').doc(productId);
        final DocumentSnapshot snap = await transaction.get(docRef);
        if (!snap.exists || snap.data() is! Map) {
          throw Exception('المنتج ${item['name'] ?? 'المطلوب'} لم يعد متوفراً');
        }
        productSnapsById[productId] = snap;
      }

      // 2. التحقق والحسابات
      int currentNumber = 1000;
      final Object? counterData = counterSnap.data();
      if (counterSnap.exists && counterData is Map) {
        final int lastNum = _toInt(counterData['lastNumber']);
        currentNumber = (lastNum > 0 ? lastNum : 1000) + 1;
      }

      double currentCashbackBalance = 0.0;
      if (userSnap != null && userSnap.exists && userSnap.data() is Map) {
        final JsonMap userData = JsonMap.from(userSnap.data() as Map);
        currentCashbackBalance = _toDouble(userData['cashbackBalance']);
      }

      if (hasRegisteredUser &&
          cleanUsedCashback > 0 &&
          currentCashbackBalance + 0.01 < cleanUsedCashback) {
        throw Exception('رصيد الكاش باك المتاح غير كافٍ لإتمام الخصم');
      }

      // حالة عمل مؤقتة لكل منتج لتفادي تضارب الكتابة عند تكرار نفس المنتج في السلة
      final Map<String, CheckoutDynamicList> productBatchesState = {};
      final Map<String, int> productStockState = {};
      final Map<String, JsonMap> productDataById = {};

      for (final entry in productSnapsById.entries) {
        final JsonMap data = JsonMap.from(entry.value.data() as Map);
        productDataById[entry.key] = data;

        final Object? rawBatches = data['batches'];
        final CheckoutDynamicList batches =
        rawBatches is List ? CheckoutDynamicList.from(rawBatches) : [];
        batches.sort((a, b) {
          final Timestamp timeA = (a is Map && a['dateAdded'] is Timestamp)
              ? a['dateAdded'] as Timestamp
              : Timestamp.now();
          final Timestamp timeB = (b is Map && b['dateAdded'] is Timestamp)
              ? b['dateAdded'] as Timestamp
              : Timestamp.now();
          return timeA.compareTo(timeB);
        });

        productBatchesState[entry.key] = batches;
        productStockState[entry.key] = _toInt(data['stockQuantity']);
      }

      final List<JsonMap> finalOrderItems = [];
      double totalOrderCostPrice = 0.0;

      for (final item in cartItems) {
        final String productId = item['productId']?.toString() ?? '';
        final JsonMap data = productDataById[productId]!;
        final int quantityToDeduct = _toInt(item['quantity']);
        if (quantityToDeduct <= 0) continue;

        final double cartUnitPrice = _roundMoney(_toDouble(item['price']));
        if (enforceLivePriceCheck && !isOfferBundleOrder) {
          final double regularPrice = _roundMoney(_toDouble(data['price']));
          final double discountPrice =
          _roundMoney(_toDouble(data['discountPrice']));
          final double liveUnitPrice =
          (discountPrice > 0 && discountPrice < regularPrice)
              ? discountPrice
              : regularPrice;
          if (liveUnitPrice > 0 && cartUnitPrice + 0.5 < liveUnitPrice) {
            throw Exception(
              'تم تحديث سعر المنتج "${data['name']}" إلى $liveUnitPrice ج.م — يرجى تحديث السلة قبل التأكيد.',
            );
          }
        }

        if (productStockState[productId]! < quantityToDeduct) {
          throw Exception(
            'الكمية المطلوبة من ${data['name']} أكبر من المتوفر في المخزن حالياً!',
          );
        }

        final CheckoutDynamicList batches = productBatchesState[productId]!;
        final List<JsonMap> updatedBatches = [];
        final List<JsonMap> consumedBatches = [];
        double itemTotalCost = 0.0;
        int remainingToDeduct = quantityToDeduct;

        for (final batchEntry in batches) {
          if (batchEntry is! Map) continue;
          final JsonMap batchData = JsonMap.from(batchEntry);
          final int batchQty = _toInt(batchData['quantity']);
          final double batchCost =
          _roundMoney(_toDouble(batchData['costPrice']));
          if (batchQty <= 0) continue;

          if (remainingToDeduct > 0) {
            if (batchQty > remainingToDeduct) {
              batchData['quantity'] = batchQty - remainingToDeduct;
              itemTotalCost =
                  _roundMoney(itemTotalCost + (remainingToDeduct * batchCost));

              consumedBatches.add({
                'quantity': remainingToDeduct,
                'costPrice': batchCost,
                'batchId': batchData['batchId'] ??
                    'batch_${DateTime.now().millisecondsSinceEpoch}',
                'supplierName': batchData['supplierName'] ??
                    batchData['supplier'] ??
                    'غير معروف',
                'supplierId': batchData['supplierId'] ?? '',
              });

              remainingToDeduct = 0;
              updatedBatches.add(batchData);
            } else {
              itemTotalCost =
                  _roundMoney(itemTotalCost + (batchQty * batchCost));

              consumedBatches.add({
                'quantity': batchQty,
                'costPrice': batchCost,
                'batchId': batchData['batchId'] ??
                    'batch_${DateTime.now().millisecondsSinceEpoch}',
                'supplierName': batchData['supplierName'] ??
                    batchData['supplier'] ??
                    'غير معروف',
                'supplierId': batchData['supplierId'] ?? '',
              });

              remainingToDeduct -= batchQty;
            }
          } else {
            updatedBatches.add(batchData);
          }
        }

        if (remainingToDeduct > 0) {
          throw Exception(
            'الكمية المطلوبة من ${data['name']} أكبر من دفعات المخزون المتاحة حالياً!',
          );
        }

        productBatchesState[productId] = updatedBatches;
        productStockState[productId] =
            productStockState[productId]! - quantityToDeduct;

        finalOrderItems.add({
          'productId': productId,
          'name': data['name'] ?? item['name'] ?? '',
          'quantity': quantityToDeduct,
          'unitPrice': cartUnitPrice,
          'totalCost': itemTotalCost,
          'consumedBatches': consumedBatches,
          'imageUrl': data['imageUrl'] ?? '',
          if (item['serialNumber'] != null &&
              item['serialNumber'].toString().trim().isNotEmpty)
            'serialNumber': item['serialNumber'].toString().trim(),
        });

        totalOrderCostPrice = _roundMoney(totalOrderCostPrice + itemTotalCost);
      }

      // 3. جميع عمليات الكتابة داخل نفس المعاملة الذرية
      final Timestamp nowTs = Timestamp.now();

      transaction.set(
        counterRef,
        {'lastNumber': currentNumber},
        SetOptions(merge: true),
      );

      for (final entry in productSnapsById.entries) {
        final String productId = entry.key;
        final int newStockQty = productStockState[productId]!;
        transaction.update(entry.value.reference, {
          'batches': productBatchesState[productId] ?? const [],
          'stockQuantity': newStockQty,
          'inStock': newStockQty > 0,
        });
      }

      String cleanAddress =
      (shippingAddress['address'] ?? 'غير متوفر').toString();
      String customerName =
      (shippingAddress['fullName'] ?? '').toString().trim();
      if (customerName.isEmpty) {
        customerName =
            '${shippingAddress['firstName'] ?? ''} ${shippingAddress['lastName'] ?? ''}'
                .trim();
      }
      if (cleanAddress.contains('(') &&
          customerName.isNotEmpty &&
          cleanAddress.contains(customerName)) {
        cleanAddress = cleanAddress.replaceAll(RegExp(r'\(.*?\)'), '').trim();
      }
      final String resolvedCustomerName =
      customerName.isNotEmpty ? customerName : 'عميل';

      final bool isPosEarned = orderType == 'pos' && cleanEarnedCashback > 0;
      final double netProductRevenue = _roundMoney(
        (cleanTotalSelling - cleanShippingFee)
            .clamp(0.0, double.infinity)
            .toDouble(),
      );
      final double grossProfit =
      _roundMoney(netProductRevenue - totalOrderCostPrice);

      final String cleanDepositMethod = depositPaymentMethod.trim().isNotEmpty
          ? depositPaymentMethod.trim()
          : paymentMethod;

      transaction.set(orderRef, {
        'id': orderRef.id,
        'orderNumber': currentNumber,
        'userId': userId,
        'orderType': orderType,
        'orderSource': 'stock',
        'sourceTrack': resolvedSourceTrack,
        'items': finalOrderItems,
        'subtotal': cleanSubtotal,
        'discountAmount': cleanDiscount,
        'couponCode': couponCode.trim(),
        'isOfferBundleOrder': isOfferBundleOrder,
        'shippingFeeCharged': cleanShippingFee,
        'actualShippingCost': cleanActualShipping,
        'paymentCommission': cleanCommission,
        'totalPrice': cleanTotalSelling,
        'totalAmount': cleanTotalSelling,
        'totalCostPrice': totalOrderCostPrice,
        'depositAmount': cleanDeposit,
        'depositPaymentMethod': cleanDepositMethod,
        'depositReference': depositReference.trim(),
        'transferReceiptUrl': transferReceiptUrl.trim(),
        'transferVerified': effectiveTransferVerified,
        'transferStatus': effectiveTransferStatus,
        'remainingCodAmount': remainingCodAmount,
        'serialNumbers': serialNumbers,
        'status': effectiveOrderStatus,
        'phone': shippingAddress['phone'] ?? 'غير متوفر',
        'address': cleanAddress,
        'customerName': resolvedCustomerName,
        'shippingAddress': shippingAddress,
        'paymentMethod': paymentMethod,
        'earnedCashback': cleanEarnedCashback,
        'usedCashback': cleanUsedCashback,
        'cashbackCredited': isPosEarned,
        'hasOnDemandCompanion': hasOnDemandCompanion,
        'combineWithOnDemandShipment': combineWithOnDemandShipment,
        'extraSplitShippingFee': cleanExtraSplitFee,
        'linkedOnDemandOrderId': '',
        'linkedOnDemandOrderCode': '',
        'idempotencyKey': cleanIdempotencyKey,
        'cancellationReversed': false,
        'financialSnapshot': {
          'subtotal': cleanSubtotal,
          'discountAmount': cleanDiscount,
          'shippingFeeCharged': cleanShippingFee,
          'actualShippingCost': cleanActualShipping,
          'paymentCommission': cleanCommission,
          'totalSellingAmount': cleanTotalSelling,
          'totalCostPrice': totalOrderCostPrice,
          'grossProfit': grossProfit,
          'depositAmount': cleanDeposit,
          'remainingCodAmount': remainingCodAmount,
          'earnedCashback': cleanEarnedCashback,
          'usedCashback': cleanUsedCashback,
          'sourceTrack': resolvedSourceTrack,
          'lockedAt': nowTs,
        },
        'orderDate': nowTs,
        'createdAt': nowTs,
      });

      // قيد العربون كالتزام تحت التسوية (deposit_advance) — لا يدخل الخزينة إلا بعد اعتماد الأدمن
      if (cleanDeposit > 0) {
        final DocumentReference depositLedgerRef = _firestore
            .collection('ledger_entries')
            .doc('deposit_advance_${orderRef.id}');
        final String debitAccount = effectiveTransferVerified
            ? _resolveTreasuryAccountLabel(cleanDepositMethod)
            : 'تحويلات بانتظار مراجعة الأدمن';

        transaction.set(depositLedgerRef, {
          'id': depositLedgerRef.id,
          'orderId': orderRef.id,
          'orderNumber': currentNumber,
          'userId': userId,
          'customerName': resolvedCustomerName,
          'date': nowTs,
          'timestamp': nowTs,
          'type': 'deposit_advance',
          'transactionType': 'deposit_advance',
          'sourceTrack': resolvedSourceTrack,
          'isLiability': true,
          'transferVerified': effectiveTransferVerified,
          'treasuryAccount': effectiveTransferVerified
              ? _resolveTreasuryAccountKey(cleanDepositMethod)
              : 'pending_verification',
          'paymentMethod': cleanDepositMethod,
          'reference': depositReference.trim(),
          'receiptUrl': transferReceiptUrl.trim(),
          'amount': cleanDeposit,
          'totalDebit': cleanDeposit,
          'totalCredit': cleanDeposit,
          'description': effectiveTransferVerified
              ? 'عربون جدية معتمد (تحت التسوية) للطلب #$currentNumber'
              : 'عربون بانتظار مراجعة واعتماد الأدمن للطلب #$currentNumber',
          'entries': [
            {
              'account': debitAccount,
              'debit': cleanDeposit,
              'credit': 0.0,
            },
            {
              'account': 'عربون عملاء تحت التسوية (التزام)',
              'debit': 0.0,
              'credit': cleanDeposit,
            },
          ],
        });
      }

      if (hasRegisteredUser && userRef != null) {
        double balanceDelta = 0.0;
        if (cleanUsedCashback > 0) balanceDelta -= cleanUsedCashback;
        if (isPosEarned) balanceDelta += cleanEarnedCashback;

        if (balanceDelta != 0.0) {
          transaction.set(
            userRef,
            {
              'cashbackBalance': FieldValue.increment(_roundMoney(balanceDelta)),
            },
            SetOptions(merge: true),
          );
        }
      }
    });

    return orderRef.id;
  }

  /// اعتماد الأدمن لإيصال التحويل البنكي / إنستا باي / المحفظة أو العربون المعلّق وترحيله للخزينة المختارة
  Future<void> verifyOrderTransferOrDeposit({
    required String orderId,
    required String verifiedBy,
    String treasuryAccount = 'bank_instapay',
    String verificationNote = '',
  }) async {
    final DocumentReference orderRef =
    _firestore.collection('orders').doc(orderId);
    final DocumentReference verifyLedgerRef = _firestore
        .collection('ledger_entries')
        .doc('verify_transfer_$orderId');
    final DocumentReference depositAdvanceRef = _firestore
        .collection('ledger_entries')
        .doc('deposit_advance_$orderId');

    await _firestore.runTransaction((tx) async {
      final DocumentSnapshot orderSnap = await tx.get(orderRef);
      final DocumentSnapshot verifyLedgerSnap = await tx.get(verifyLedgerRef);
      final DocumentSnapshot depositAdvanceSnap =
      await tx.get(depositAdvanceRef);

      if (!orderSnap.exists || orderSnap.data() is! Map) {
        throw Exception('الطلب غير موجود');
      }

      final JsonMap orderData = JsonMap.from(orderSnap.data() as Map);
      final String currentStatus =
      (orderData['status'] ?? '').toString().trim().toLowerCase();
      if (currentStatus == 'cancelled' || currentStatus == 'ملغي') {
        throw Exception('لا يمكن اعتماد تحويل لطلب ملغي');
      }
      if (orderData['transferVerified'] == true) {
        return;
      }

      final Timestamp nowTs = Timestamp.now();
      final double depositAmount = _roundMoney(_toDouble(orderData['depositAmount']));
      final double totalAmount = _roundMoney(
        _toDouble(orderData['totalAmount'] ?? orderData['totalPrice']),
      );
      final double verifiedAmount =
      depositAmount > 0 ? depositAmount : totalAmount;
      final String resolvedAccountLabel =
      _treasuryLabelFromKey(treasuryAccount);
      final String sourceTrack =
      (orderData['sourceTrack'] ?? 'owned_stock').toString();

      final JsonMap orderUpdates = {
        'transferVerified': true,
        'transferStatus': 'verified',
        'transferVerifiedAt': nowTs,
        'transferVerifiedBy': verifiedBy.trim(),
        'treasuryAccount': treasuryAccount,
        if (verificationNote.trim().isNotEmpty)
          'transferVerificationNote': verificationNote.trim(),
        'updatedAt': nowTs,
      };
      if ((orderData['status'] ?? '').toString() == 'Pending Transfer Review') {
        orderUpdates['status'] = 'Pending';
      }

      tx.update(orderRef, orderUpdates);

      if (depositAdvanceSnap.exists) {
        tx.update(depositAdvanceRef, {
          'transferVerified': true,
          'treasuryAccount': treasuryAccount,
          'verifiedAt': nowTs,
          'verifiedBy': verifiedBy.trim(),
        });
      }

      if (verifiedAmount > 0 && !verifyLedgerSnap.exists) {
        final String creditAccount = depositAmount > 0
            ? 'عربون عملاء تحت التسوية (التزام)'
            : 'تحويلات عملاء معتمدة';
        tx.set(verifyLedgerRef, {
          'id': verifyLedgerRef.id,
          'orderId': orderId,
          'orderNumber': orderData['orderNumber'] ?? '',
          'userId': orderData['userId'] ?? '',
          'customerName': orderData['customerName'] ?? '',
          'date': nowTs,
          'timestamp': nowTs,
          'type': depositAmount > 0 ? 'deposit_verified' : 'transfer_verified',
          'transactionType':
          depositAmount > 0 ? 'deposit_verified' : 'transfer_verified',
          'sourceTrack': sourceTrack,
          'isLiability': depositAmount > 0,
          'transferVerified': true,
          'treasuryAccount': treasuryAccount,
          'verifiedBy': verifiedBy.trim(),
          'amount': verifiedAmount,
          'totalDebit': verifiedAmount,
          'totalCredit': verifiedAmount,
          'description':
          'اعتماد تحويل/عربون للطلب #${orderData['orderNumber'] ?? orderId} ($resolvedAccountLabel)',
          'entries': [
            {
              'account': resolvedAccountLabel,
              'debit': verifiedAmount,
              'credit': 0.0,
            },
            {
              'account': creditAccount,
              'debit': 0.0,
              'credit': verifiedAmount,
            },
          ],
        });
      }
    });
  }

  /// حفظ السيريال نمبر للأصناف فوق السقف وقت تجهيز الطلب
  Future<void> updateOrderSerialNumbers({
    required String orderId,
    required CheckoutStringList serialNumbers,
  }) async {
    final CheckoutStringList cleaned = serialNumbers
        .map((s) => s.trim())
        .where((s) => s.isNotEmpty)
        .toList();
    await _firestore.collection('orders').doc(orderId).update({
      'serialNumbers': cleaned,
      'serialRecordedAt': Timestamp.now(),
      'updatedAt': Timestamp.now(),
    });
  }

  /// ربط طلب المخزون بطلب التوريد المرافق في حالة السلة المختلطة (طلب واحد مرجعي للعميل)
  Future<void> linkOnDemandCompanionOrder({
    required String stockOrderId,
    required String onDemandOrderId,
    required String onDemandOrderCode,
    required bool combineWithOnDemandShipment,
  }) async {
    if (stockOrderId.trim().isEmpty || onDemandOrderId.trim().isEmpty) return;
    await _firestore.collection('orders').doc(stockOrderId).update({
      'hasOnDemandCompanion': true,
      'linkedOnDemandOrderId': onDemandOrderId.trim(),
      'linkedOnDemandOrderCode': onDemandOrderCode.trim(),
      'combineWithOnDemandShipment': combineWithOnDemandShipment,
      'updatedAt': Timestamp.now(),
    });
  }

  /// الإلغاء الشامل (إرجاع المخزون FIFO + القيد العكسي المقاوم للتكرار + عكس العربون + تسوية الكاش باك)
  Future<void> cancelOrderWithFIFORefund(String orderId) async {
    final DocumentReference orderRef =
    _firestore.collection('orders').doc(orderId);
    final DocumentReference ledgerRef =
    _firestore.collection('ledger_entries').doc('cancel_order_$orderId');
    final DocumentReference depositReversalRef =
    _firestore.collection('ledger_entries').doc('rev_deposit_$orderId');

    await _firestore.runTransaction((transaction) async {
      // 1. جميع عمليات القراءة أولاً
      final DocumentSnapshot orderSnap = await transaction.get(orderRef);
      final DocumentSnapshot depositRevSnap =
      await transaction.get(depositReversalRef);
      if (!orderSnap.exists || orderSnap.data() is! Map) {
        throw Exception('الطلب غير موجود');
      }
      final JsonMap orderData = JsonMap.from(orderSnap.data() as Map);

      final String currentStatus =
      (orderData['status'] ?? '').toString().trim().toLowerCase();
      if (currentStatus == 'cancelled' ||
          currentStatus == 'ملغي' ||
          orderData['cancellationReversed'] == true) {
        throw Exception('الطلب ملغي بالفعل');
      }

      final Object? rawItems = orderData['items'] ?? orderData['cartItems'];
      final CheckoutDynamicList items =
      rawItems is List ? CheckoutDynamicList.from(rawItems) : [];

      final Map<String, DocumentSnapshot> productSnaps = {};
      for (final rawItem in items) {
        if (rawItem is! Map) continue;
        final String productId =
            rawItem['productId']?.toString() ?? rawItem['id']?.toString() ?? '';
        if (productId.isEmpty || productSnaps.containsKey(productId)) continue;
        productSnaps[productId] = await transaction.get(
          _firestore.collection('products').doc(productId),
        );
      }

      final String userId = (orderData['userId'] ?? '').toString().trim();
      final double usedCashback =
      _roundMoney(_toDouble(orderData['usedCashback']));
      final double earnedCashback =
      _roundMoney(_toDouble(orderData['earnedCashback']));
      final bool cashbackCredited = orderData['cashbackCredited'] == true;
      final bool hasRegisteredUser = userId.isNotEmpty && userId != 'guest';

      final Map<String, CheckoutDynamicList> productBatchesState = {};
      final Map<String, int> productStockState = {};
      for (final entry in productSnaps.entries) {
        if (entry.value.exists && entry.value.data() is Map) {
          final JsonMap pData = JsonMap.from(entry.value.data() as Map);
          final Object? rawB = pData['batches'];
          productBatchesState[entry.key] =
          rawB is List ? CheckoutDynamicList.from(rawB) : [];
          productStockState[entry.key] = _toInt(pData['stockQuantity']);
        }
      }

      final Timestamp nowTs = Timestamp.now();

      // 2. إرجاع المخزون بنظام FIFO
      for (final rawItem in items) {
        if (rawItem is! Map) continue;
        final JsonMap item = JsonMap.from(rawItem);
        final String productId =
            item['productId']?.toString() ?? item['id']?.toString() ?? '';
        final Object? rawConsumed = item['consumedBatches'];
        final CheckoutDynamicList consumedBatches =
        rawConsumed is List ? CheckoutDynamicList.from(rawConsumed) : [];
        final int quantityToRestore = _toInt(item['quantity']);

        if (productId.isEmpty || !productStockState.containsKey(productId)) {
          continue;
        }

        final CheckoutDynamicList batches = productBatchesState[productId]!;
        int restoredFromBatches = 0;

        for (final cb in consumedBatches) {
          if (cb is! Map) continue;
          final JsonMap cbMap = JsonMap.from(cb);
          final int cbQty = _toInt(cbMap['quantity']);
          if (cbQty <= 0) continue;

          restoredFromBatches += cbQty;
          batches.add({
            'batchId': cbMap['batchId'] ??
                'refund_${DateTime.now().millisecondsSinceEpoch}',
            'quantity': cbQty,
            'costPrice': _roundMoney(_toDouble(cbMap['costPrice'])),
            'supplierName':
            cbMap['supplierName'] ?? cbMap['supplier'] ?? 'Unknown',
            'supplier':
            cbMap['supplier'] ?? cbMap['supplierName'] ?? 'Unknown',
            'supplierId': cbMap['supplierId'] ?? '',
            'dateAdded': nowTs,
          });
        }

        if (restoredFromBatches < quantityToRestore) {
          final int missingQty = quantityToRestore - restoredFromBatches;
          final double fallbackUnitCost = quantityToRestore > 0
              ? _roundMoney(_toDouble(item['totalCost']) / quantityToRestore)
              : 0.0;
          batches.add({
            'batchId': 'refund_fb_${DateTime.now().millisecondsSinceEpoch}',
            'quantity': missingQty,
            'costPrice': fallbackUnitCost,
            'supplierName': 'Unknown',
            'supplier': 'Unknown',
            'supplierId': '',
            'dateAdded': nowTs,
          });
        }

        productStockState[productId] =
            productStockState[productId]! + quantityToRestore;
      }

      for (final entry in productSnaps.entries) {
        if (!entry.value.exists) continue;
        final String productId = entry.key;
        final int newStock = productStockState[productId]!;
        transaction.update(entry.value.reference, {
          'batches': productBatchesState[productId] ?? const [],
          'stockQuantity': newStock,
          'inStock': newStock > 0,
        });
      }

      // 3. تحديث حالة الطلب مع قفل الإلغاء العكسي
      transaction.update(orderRef, {
        'status': 'Cancelled',
        'cancellationReversed': true,
        'cancelledAt': nowTs,
      });

      // 4. تسوية محفظة الكاش باك للعميل عند الإلغاء
      if (hasRegisteredUser) {
        double cashbackDelta = 0.0;
        if (usedCashback > 0) cashbackDelta += usedCashback;
        if (cashbackCredited && earnedCashback > 0) {
          cashbackDelta -= earnedCashback;
        }
        if (cashbackDelta != 0.0) {
          transaction.set(
            _firestore.collection('users').doc(userId),
            {
              'cashbackBalance':
              FieldValue.increment(_roundMoney(cashbackDelta)),
            },
            SetOptions(merge: true),
          );
        }
      }

      // 5. عكس العربون إن وجد
      final double depositAmount =
      _roundMoney(_toDouble(orderData['depositAmount']));
      final bool transferVerified = orderData['transferVerified'] == true;
      final String sourceTrack =
      (orderData['sourceTrack'] ?? 'owned_stock').toString();

      if (depositAmount > 0 && !depositRevSnap.exists) {
        final String depositMethod =
        (orderData['depositPaymentMethod'] ?? orderData['paymentMethod'] ?? '')
            .toString();
        final String creditAccount = transferVerified
            ? _resolveTreasuryAccountLabel(depositMethod)
            : 'تحويلات بانتظار مراجعة الأدمن';

        transaction.set(depositReversalRef, {
          'id': depositReversalRef.id,
          'orderId': orderId,
          'orderNumber': orderData['orderNumber'],
          'userId': orderData['userId'],
          'date': nowTs,
          'timestamp': nowTs,
          'type': 'deposit_refund_reversal',
          'sourceTrack': sourceTrack,
          'isReversal': true,
          'reversesEntryId': 'deposit_advance_$orderId',
          'amount': depositAmount,
          'totalDebit': depositAmount,
          'totalCredit': depositAmount,
          'description':
          'قيد عكسي لرد/إلغاء العربون للطلب #${orderData['orderNumber'] ?? orderId}',
          'entries': [
            {
              'account': 'عربون عملاء تحت التسوية (التزام)',
              'debit': depositAmount,
              'credit': 0.0,
            },
            {
              'account': creditAccount,
              'debit': 0.0,
              'credit': depositAmount,
            },
          ],
        });
      }

      // 6. إنشاء القيد المحاسبي المزدوج العكسي
      final double totalSellingAmount = _roundMoney(
        _toDouble(orderData['totalAmount'] ?? orderData['totalPrice']),
      );
      final double totalCostPrice =
      _roundMoney(_toDouble(orderData['totalCostPrice']));
      final double discountAmount =
      _roundMoney(_toDouble(orderData['discountAmount']));
      final double subtotalValue =
      _roundMoney(_toDouble(orderData['subtotal']));
      final double shippingCharged =
      _roundMoney(_toDouble(orderData['shippingFeeCharged']));
      final String paymentMethod = (orderData['paymentMethod'] ?? '').toString();

      final bool wasUnverifiedPrepaid =
          isElectronicTransferMethod(paymentMethod) && !transferVerified;
      final String paymentAccount = wasUnverifiedPrepaid
          ? 'تحويلات بانتظار مراجعة الأدمن'
          : _resolveTreasuryAccountLabel(paymentMethod);

      final double debitSalesAmount = _roundMoney(
        subtotalValue > 0 ? subtotalValue + shippingCharged : totalSellingAmount,
      );
      final double effectiveDiscountCredit =
      debitSalesAmount >= totalSellingAmount
          ? _roundMoney(debitSalesAmount - totalSellingAmount)
          : discountAmount;

      transaction.set(ledgerRef, {
        'id': ledgerRef.id,
        'orderId': orderId,
        'orderNumber': orderData['orderNumber'],
        'userId': orderData['userId'],
        'date': nowTs,
        'timestamp': nowTs,
        'type': 'Refund',
        'sourceTrack': sourceTrack,
        'transferVerified': transferVerified,
        'isReversal': true,
        'entries': [
          {
            'account': paymentAccount,
            'debit': 0.0,
            'credit': totalSellingAmount,
          },
          if (effectiveDiscountCredit > 0)
            {
              'account': 'الخصم المسموح به (كوبونات)',
              'debit': 0.0,
              'credit': effectiveDiscountCredit,
            },
          {
            'account': 'مردودات المبيعات',
            'debit': debitSalesAmount,
            'credit': 0.0,
          },
          {
            'account': 'تكلفة البضاعة المباعة',
            'debit': 0.0,
            'credit': totalCostPrice,
          },
          {
            'account': 'المخزون',
            'debit': totalCostPrice,
            'credit': 0.0,
          },
        ],
        'totalDebit': _roundMoney(debitSalesAmount + totalCostPrice),
        'totalCredit': _roundMoney(
          totalSellingAmount + effectiveDiscountCredit + totalCostPrice,
        ),
      });
    });
  }

  String _resolveTreasuryAccountKey(String paymentMethod) {
    final String lower = paymentMethod.toLowerCase();
    if (lower.contains('instapay') ||
        lower.contains('إنستا') ||
        lower.contains('انستا') ||
        lower.contains('bank') ||
        lower.contains('بنك') ||
        lower.contains('تحويل')) {
      return 'bank_instapay';
    }
    if (lower.contains('wallet') ||
        lower.contains('محفظ') ||
        lower.contains('vodafone') ||
        lower.contains('فودافون')) {
      return 'e_wallet';
    }
    return 'cash_drawer';
  }

  String _resolveTreasuryAccountLabel(String paymentMethod) {
    final String lower = paymentMethod.toLowerCase();
    if (lower.contains('instapay') ||
        lower.contains('إنستا') ||
        lower.contains('انستا') ||
        lower.contains('bank') ||
        lower.contains('بنك') ||
        lower.contains('تحويل')) {
      return 'حساب إنستا باي (InstaPay)';
    }
    if (lower.contains('wallet') ||
        lower.contains('محفظ') ||
        lower.contains('vodafone') ||
        lower.contains('فودافون')) {
      return 'المحفظة الإلكترونية';
    }
    if (lower.contains('card') ||
        lower.contains('فيزا') ||
        lower.contains('paymob')) {
      return 'بوابة الدفع (Paymob)';
    }
    return 'الخزينة (كاش)';
  }

  String _treasuryLabelFromKey(String key) {
    switch (key) {
      case 'bank_instapay':
        return 'حساب إنستا باي / البنك';
      case 'e_wallet':
        return 'المحفظة الإلكترونية';
      case 'courier_custody':
        return 'عهد شركات الشحن';
      case 'runner_custody':
        return 'عهد المناديب';
      default:
        return 'الخزينة (كاش)';
    }
  }
}