import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';

typedef ReturnsJsonMap = Map<String, dynamic>;
typedef ReturnsStringList = List<String>;
typedef ReturnsDynamicList = List<dynamic>;

class AdminReturnsRepo {
  static const String pathGoodFifo = 'good_restock_fifo';
  static const String pathDamaged = 'damaged_rma_or_loss';
  static const String pathExchange = 'exchange_replacement';
  static const String pathRts = 'rts_refused_delivery';
  static const String pathOnDemandReject = 'on_demand_supplier_rejected';

  final FirebaseFirestore _firestore = FirebaseFirestore.instance;
  final FirebaseAuth _auth = FirebaseAuth.instance;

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

  String _treasuryLabelFromKey(String key, String fallbackPaymentMethod) {
    switch (key) {
      case 'cash_drawer':
        return 'الخزينة (كاش)';
      case 'bank_instapay':
        return 'حساب إنستا باي / البنك';
      case 'e_wallet':
        return 'المحفظة الإلكترونية';
      case 'courier_custody':
        return 'عهد شركات الشحن';
      default:
        final String lower = fallbackPaymentMethod.toLowerCase();
        if (lower.contains('instapay') ||
            lower.contains('إنستا') ||
            lower.contains('بنك')) {
          return 'حساب إنستا باي / البنك';
        }
        if (lower.contains('wallet') || lower.contains('محفظ')) {
          return 'المحفظة الإلكترونية';
        }
        if (lower.contains('card') ||
            lower.contains('فيزا') ||
            lower.contains('paymob')) {
          return 'بوابة الدفع (Paymob)';
        }
        return 'الخزينة (كاش)';
    }
  }

  Future<dynamic> getPendingReturns() async {
    try {
      final QuerySnapshot snap = await _firestore
          .collection('return_requests')
          .where('status', isEqualTo: 'Pending Approval')
          .orderBy('requestDate', descending: true)
          .get();

      return snap.docs.map((doc) {
        final Object? raw = doc.data();
        final ReturnsJsonMap data =
        raw is Map ? ReturnsJsonMap.from(raw) : ReturnsJsonMap();
        data['id'] = doc.id;
        return data;
      }).toList();
    } catch (e) {
      throw Exception('فشل جلب المرتجعات: $e');
    }
  }

  Future<dynamic> getCompletedReturnsLog() async {
    try {
      final QuerySnapshot snap = await _firestore
          .collection('return_requests')
          .where('status', whereIn: const ['Approved', 'Rejected'])
          .orderBy('requestDate', descending: true)
          .get();

      return snap.docs.map((doc) {
        final Object? raw = doc.data();
        final ReturnsJsonMap data =
        raw is Map ? ReturnsJsonMap.from(raw) : ReturnsJsonMap();
        data['id'] = doc.id;
        return data;
      }).toList();
    } catch (e) {
      throw Exception('فشل جلب سجل المرتجعات: $e');
    }
  }

  /// اعتماد المرتجع بالـ 5 مسارات بشكل ذري وآمن للمخزون والـ FIFO والقيد المحاسبي المزدوج
  Future<void> approveReturn(String returnId, Map returnData) async {
    final DocumentReference returnRef =
    _firestore.collection('return_requests').doc(returnId);
    final ReturnsJsonMap decisionData = ReturnsJsonMap.from(returnData);

    await _firestore.runTransaction((transaction) async {
      // 1. قراءة طلب الإرجاع الفعلي من السيرفر لمنع الاعتماد المكرر
      final DocumentSnapshot returnSnap = await transaction.get(returnRef);
      if (!returnSnap.exists || returnSnap.data() is! Map) {
        throw Exception('طلب الإرجاع غير موجود');
      }

      final ReturnsJsonMap dbReturnData =
      ReturnsJsonMap.from(returnSnap.data() as Map);
      if (dbReturnData['status'] != 'Pending Approval') {
        throw Exception('تمت معالجة طلب الإرجاع هذا مسبقاً');
      }

      // دمج قرار الأدمن القادم من الـ Modal مع بيانات المستند الأصلية
      final ReturnsJsonMap effectiveReturnData = {
        ...dbReturnData,
        ...decisionData,
        'status': dbReturnData['status'],
      };

      final String resolutionType =
      (effectiveReturnData['resolutionType'] ?? pathGoodFifo)
          .toString()
          .trim();
      final String orderId =
      (effectiveReturnData['orderId'] ?? '').toString().trim();
      final bool isOnDemandOrderSource =
          effectiveReturnData['isOnDemandOrder'] == true ||
              resolutionType == pathOnDemandReject;

      if (orderId.isEmpty && resolutionType != pathOnDemandReject) {
        throw Exception('بيانات الطلب المرتبط بالمرتجع غير مكتملة');
      }

      // قراءة الطلب الأصلي (orders أو on_demand_orders)
      DocumentReference? orderRef;
      DocumentSnapshot? orderSnap;
      bool resolvedOrderIsOnDemand = false;

      if (orderId.isNotEmpty) {
        final DocumentReference stockOrderRef =
        _firestore.collection('orders').doc(orderId);
        final DocumentSnapshot stockOrderSnap =
        await transaction.get(stockOrderRef);
        if (stockOrderSnap.exists && stockOrderSnap.data() is Map) {
          orderRef = stockOrderRef;
          orderSnap = stockOrderSnap;
        } else if (isOnDemandOrderSource) {
          final DocumentReference odOrderRef =
          _firestore.collection('on_demand_orders').doc(orderId);
          final DocumentSnapshot odOrderSnap =
          await transaction.get(odOrderRef);
          if (odOrderSnap.exists && odOrderSnap.data() is Map) {
            orderRef = odOrderRef;
            orderSnap = odOrderSnap;
            resolvedOrderIsOnDemand = true;
          }
        }
      }

      if (orderSnap == null && resolutionType != pathOnDemandReject) {
        throw Exception('الطلب الأصلي غير موجود');
      }

      final ReturnsJsonMap orderData =
      (orderSnap != null && orderSnap.data() is Map)
          ? ReturnsJsonMap.from(orderSnap.data() as Map)
          : ReturnsJsonMap();

      final String itemsFieldKey =
      orderData.containsKey('items') ? 'items' : 'cartItems';
      final Object? rawOrderItemsObj = orderData[itemsFieldKey];
      final List<ReturnsJsonMap> updatedOrderItems = [];
      if (rawOrderItemsObj is List) {
        for (final entry in rawOrderItemsObj) {
          if (entry is Map) {
            updatedOrderItems.add(ReturnsJsonMap.from(entry));
          }
        }
      }

      final bool isPartial = effectiveReturnData['isPartial'] == true;
      final Object? rawReturnedItemsObj = effectiveReturnData['returnedItems'] ??
          effectiveReturnData['items'];
      final ReturnsDynamicList rawReturnedItems =
      rawReturnedItemsObj is List ? ReturnsDynamicList.from(rawReturnedItemsObj) : [];

      // خريطة الكميات المطلوب إرجاعها لكل منتج
      final Map<String, int> requestedQtyByProduct = {};
      if (isPartial && rawReturnedItems.isNotEmpty) {
        for (final rawItem in rawReturnedItems) {
          if (rawItem is! Map) continue;
          final ReturnsJsonMap itemMap = ReturnsJsonMap.from(rawItem);
          final String productId =
          (itemMap['productId'] ?? itemMap['id'] ?? '').toString().trim();
          final int qty = _toInt(
            itemMap['returnQuantity'] ?? itemMap['quantity'],
          );
          if (productId.isNotEmpty && qty > 0) {
            requestedQtyByProduct[productId] =
                (requestedQtyByProduct[productId] ?? 0) + qty;
          }
        }
      } else {
        for (final itemMap in updatedOrderItems) {
          final String productId =
          (itemMap['productId'] ?? itemMap['id'] ?? '').toString().trim();
          final int orderedQty = _toInt(itemMap['quantity']);
          final int alreadyReturned = _toInt(itemMap['returnedQuantity']);
          final int remainingQty = orderedQty - alreadyReturned;
          if (productId.isNotEmpty && remainingQty > 0) {
            requestedQtyByProduct[productId] =
                (requestedQtyByProduct[productId] ?? 0) + remainingQty;
          }
        }
      }

      if (requestedQtyByProduct.isEmpty &&
          resolutionType != pathOnDemandReject) {
        throw Exception('لا توجد كميات متبقية قابلة للإرجاع في هذا الطلب');
      }

      // معلمات قرار الأدمن الإضافية للـ 5 مسارات
      final String damagedAction =
      (effectiveReturnData['damagedAction'] ?? 'damaged_expense')
          .toString()
          .trim(); // supplier_rma | damaged_expense
      final String rmaSupplierId =
      (effectiveReturnData['rmaSupplierId'] ?? '').toString().trim();
      final String rmaSupplierName =
      (effectiveReturnData['rmaSupplierName'] ?? '').toString().trim();

      final String exchangeProductId =
      (effectiveReturnData['exchangeProductId'] ?? '').toString().trim();
      final String exchangeProductName =
      (effectiveReturnData['exchangeProductName'] ?? '').toString().trim();
      final int exchangeQuantity =
      _toInt(effectiveReturnData['exchangeQuantity']);
      final double exchangeUnitPrice =
      _roundMoney(_toDouble(effectiveReturnData['exchangeUnitPrice']));
      final bool exchangeReturnedIsGood =
          effectiveReturnData['exchangeReturnedIsGood'] != false;

      final double rtsShippingLoss =
      _roundMoney(_toDouble(effectiveReturnData['rtsShippingLoss']));
      final String rtsDepositAction =
      (effectiveReturnData['rtsDepositAction'] ?? 'none')
          .toString()
          .trim(); // forfeit | refund | none

      final String onDemandAction =
      (effectiveReturnData['onDemandAction'] ?? 'convert_to_stock')
          .toString()
          .trim(); // convert_to_stock | charge_supplier
      final String targetStockProductId =
      (effectiveReturnData['targetStockProductId'] ?? '').toString().trim();
      final String odConvertProductName =
      (effectiveReturnData['odConvertProductName'] ?? '').toString().trim();
      final double odConvertUnitCost =
      _roundMoney(_toDouble(effectiveReturnData['odConvertUnitCost']));
      final double odConvertSellingPrice =
      _roundMoney(_toDouble(effectiveReturnData['odConvertSellingPrice']));
      final int odConvertQuantity =
      _toInt(effectiveReturnData['odConvertQuantity']);
      final String odSupplierId = (effectiveReturnData['odSupplierId'] ??
          orderData['activeSupplierId'] ??
          '')
          .toString()
          .trim();
      final String odSupplierName = (effectiveReturnData['odSupplierName'] ??
          orderData['activeSupplierName'] ??
          'مورد توريد')
          .toString()
          .trim();

      final double cashbackClawbackAmount = _roundMoney(
        _toDouble(effectiveReturnData['cashbackClawbackAmount']),
      );
      final double couponClawbackAmount = _roundMoney(
        _toDouble(effectiveReturnData['couponClawbackAmount']),
      );
      final String treasuryAccountKey =
      (effectiveReturnData['treasuryAccount'] ?? '').toString().trim();

      final ReturnsStringList verifiedSerialNumbers = [];
      final Object? rawVerifiedSerials =
      effectiveReturnData['verifiedSerialNumbers'];
      if (rawVerifiedSerials is List) {
        for (final s in rawVerifiedSerials) {
          final String trimmed = s?.toString().trim() ?? '';
          if (trimmed.isNotEmpty) verifiedSerialNumbers.add(trimmed);
        }
      }

      // 2. جميع عمليات القراءة الإضافية قبل أي كتابة
      final Set<String> productIdsToRead = {};
      if (!resolvedOrderIsOnDemand) {
        productIdsToRead.addAll(requestedQtyByProduct.keys);
      }
      if (resolutionType == pathExchange && exchangeProductId.isNotEmpty) {
        productIdsToRead.add(exchangeProductId);
      }
      if (resolutionType == pathOnDemandReject &&
          onDemandAction == 'convert_to_stock' &&
          targetStockProductId.isNotEmpty) {
        productIdsToRead.add(targetStockProductId);
      }

      final Map<String, DocumentSnapshot> productSnaps = {};
      for (final productId in productIdsToRead) {
        productSnaps[productId] = await transaction.get(
          _firestore.collection('products').doc(productId),
        );
      }

      final String userId = (orderData['userId'] ?? '').toString().trim();
      DocumentReference? userRef;
      DocumentSnapshot? userSnap;
      if (cashbackClawbackAmount > 0 &&
          userId.isNotEmpty &&
          userId != 'guest') {
        userRef = _firestore.collection('users').doc(userId);
        userSnap = await transaction.get(userRef);
      }

      DocumentReference? rmaSupplierRef;
      DocumentSnapshot? rmaSupplierSnap;
      if (resolutionType == pathDamaged &&
          damagedAction == 'supplier_rma' &&
          rmaSupplierId.isNotEmpty) {
        rmaSupplierRef = _firestore.collection('suppliers').doc(rmaSupplierId);
        rmaSupplierSnap = await transaction.get(rmaSupplierRef);
      }

      DocumentReference? odSupplierRef;
      DocumentSnapshot? odSupplierSnap;
      if (resolutionType == pathOnDemandReject &&
          onDemandAction == 'charge_supplier' &&
          odSupplierId.isNotEmpty) {
        odSupplierRef =
            _firestore.collection('on_demand_suppliers').doc(odSupplierId);
        odSupplierSnap = await transaction.get(odSupplierRef);
      }

      // تجهيز حالة العمل المؤقتة للمنتجات لتفادي الكتابة المتكررة على نفس المستند
      final Map<String, ReturnsDynamicList> productBatchesState = {};
      final Map<String, int> productStockState = {};
      final Map<String, int> productDamagedDelta = {};
      final Map<String, ReturnsJsonMap> productRawDataById = {};

      for (final entry in productSnaps.entries) {
        if (entry.value.exists && entry.value.data() is Map) {
          final ReturnsJsonMap pData =
          ReturnsJsonMap.from(entry.value.data() as Map);
          productRawDataById[entry.key] = pData;
          final Object? rawBatches = pData['batches'];
          productBatchesState[entry.key] =
          rawBatches is List ? ReturnsDynamicList.from(rawBatches) : [];
          productStockState[entry.key] = _toInt(pData['stockQuantity']);
        }
      }

      final Timestamp nowTs = Timestamp.now();
      final bool shouldRestoreToSellableStock =
          resolutionType == pathGoodFifo ||
              resolutionType == pathRts ||
              (resolutionType == pathExchange && exchangeReturnedIsGood);

      // 3. معالجة استرجاع الكميات وتكلفة الـ FIFO بدقة لكل صنف
      double totalCostPriceForRefund = 0.0;
      double returnedItemsGrossSubtotal = 0.0;
      int totalReturnedUnits = 0;
      String inferredSupplierName = rmaSupplierName;
      final Map<String, int> remainingRequestByProduct =
      Map<String, int>.from(requestedQtyByProduct);

      for (int i = 0; i < updatedOrderItems.length; i++) {
        final ReturnsJsonMap itemMap = ReturnsJsonMap.from(updatedOrderItems[i]);
        final String productId =
        (itemMap['productId'] ?? itemMap['id'] ?? '').toString().trim();
        if (productId.isEmpty) continue;

        final int wantedForProduct = remainingRequestByProduct[productId] ?? 0;
        if (wantedForProduct <= 0) continue;

        final int orderedQty = _toInt(itemMap['quantity']);
        final int alreadyReturned = _toInt(itemMap['returnedQuantity']);
        final int remainingOrderItemQty = orderedQty - alreadyReturned;
        if (remainingOrderItemQty <= 0) continue;

        final int quantityToRestore = wantedForProduct <= remainingOrderItemQty
            ? wantedForProduct
            : remainingOrderItemQty;

        remainingRequestByProduct[productId] =
            wantedForProduct - quantityToRestore;
        totalReturnedUnits += quantityToRestore;

        final double unitPrice = _roundMoney(
          _toDouble(itemMap['unitPrice'] ?? itemMap['price']),
        );
        returnedItemsGrossSubtotal = _roundMoney(
          returnedItemsGrossSubtotal + (unitPrice * quantityToRestore),
        );

        final Object? rawConsumed = itemMap['consumedBatches'];
        final ReturnsDynamicList consumedBatches =
        rawConsumed is List ? ReturnsDynamicList.from(rawConsumed) : [];
        final ReturnsDynamicList remainingConsumedBatches = [];
        int remainingUnitsToCost = quantityToRestore;
        double itemRestoredCost = 0.0;

        final ReturnsDynamicList? productBatches =
        productBatchesState[productId];

        for (final cb in consumedBatches) {
          if (cb is! Map) continue;
          final ReturnsJsonMap cbMap = ReturnsJsonMap.from(cb);
          final int cbQty = _toInt(cbMap['quantity']);
          final double cbCost = _roundMoney(_toDouble(cbMap['costPrice']));
          if (cbQty <= 0) continue;

          if (inferredSupplierName.isEmpty) {
            final String sName =
            (cbMap['supplierName'] ?? cbMap['supplier'] ?? '')
                .toString()
                .trim();
            if (sName.isNotEmpty && sName != 'Unknown' && sName != 'غير معروف') {
              inferredSupplierName = sName;
            }
          }

          if (remainingUnitsToCost > 0) {
            final int restoreFromBatch =
            cbQty <= remainingUnitsToCost ? cbQty : remainingUnitsToCost;
            itemRestoredCost =
                _roundMoney(itemRestoredCost + (cbCost * restoreFromBatch));

            if (shouldRestoreToSellableStock && productBatches != null) {
              productBatches.add({
                'batchId': cbMap['batchId'] ??
                    'return_${DateTime.now().millisecondsSinceEpoch}_$i',
                'quantity': restoreFromBatch,
                'costPrice': cbCost,
                'supplierName':
                cbMap['supplierName'] ?? cbMap['supplier'] ?? 'Unknown',
                'supplier':
                cbMap['supplier'] ?? cbMap['supplierName'] ?? 'Unknown',
                'supplierId': cbMap['supplierId'] ?? '',
                'dateAdded': nowTs,
              });
            }

            remainingUnitsToCost -= restoreFromBatch;
            final int leftoverInBatch = cbQty - restoreFromBatch;
            if (leftoverInBatch > 0) {
              cbMap['quantity'] = leftoverInBatch;
              remainingConsumedBatches.add(cbMap);
            }
          } else {
            remainingConsumedBatches.add(cbMap);
          }
        }

        // احتياطي في حال عدم وجود consumedBatches كافية
        if (remainingUnitsToCost > 0) {
          final double totalItemCost = _toDouble(
            itemMap['totalCost'] ??
                (_toDouble(itemMap['costPrice'] ?? itemMap['wholesalePrice']) *
                    orderedQty),
          );
          final double fallbackUnitCost = orderedQty > 0
              ? _roundMoney(totalItemCost / orderedQty)
              : 0.0;
          itemRestoredCost = _roundMoney(
            itemRestoredCost + (fallbackUnitCost * remainingUnitsToCost),
          );

          if (shouldRestoreToSellableStock && productBatches != null) {
            productBatches.add({
              'batchId':
              'return_fallback_${DateTime.now().millisecondsSinceEpoch}_$i',
              'quantity': remainingUnitsToCost,
              'costPrice': fallbackUnitCost,
              'supplierName': inferredSupplierName.isNotEmpty
                  ? inferredSupplierName
                  : 'Unknown',
              'supplier': inferredSupplierName.isNotEmpty
                  ? inferredSupplierName
                  : 'Unknown',
              'supplierId': rmaSupplierId,
              'dateAdded': nowTs,
            });
          }
        }

        totalCostPriceForRefund =
            _roundMoney(totalCostPriceForRefund + itemRestoredCost);

        if (productStockState.containsKey(productId)) {
          if (shouldRestoreToSellableStock) {
            productStockState[productId] =
                productStockState[productId]! + quantityToRestore;
          } else if (resolutionType == pathDamaged ||
              (resolutionType == pathExchange && !exchangeReturnedIsGood)) {
            productDamagedDelta[productId] =
                (productDamagedDelta[productId] ?? 0) + quantityToRestore;
          }
        }

        itemMap['returnedQuantity'] = alreadyReturned + quantityToRestore;
        itemMap['consumedBatches'] = remainingConsumedBatches;
        updatedOrderItems[i] = itemMap;
      }

      if (resolutionType != pathOnDemandReject) {
        for (final entry in remainingRequestByProduct.entries) {
          if (entry.value > 0) {
            throw Exception(
              'الكمية المطلوبة للإرجاع تتجاوز الكمية المتبقية في الطلب',
            );
          }
        }
      }

      final bool isFullyReturned = updatedOrderItems.isNotEmpty &&
          updatedOrderItems.every((item) {
            final int orderedQty = _toInt(item['quantity']);
            final int returnedQty = _toInt(item['returnedQuantity']);
            return returnedQty >= orderedQty;
          });

      // 4. معالجة خصم المنتج البديل بنظام FIFO (في حالة الاستبدال)
      double replacementTotalSelling = 0.0;
      double replacementFifoCost = 0.0;
      double exchangeDiffAmount = 0.0;

      if (resolutionType == pathExchange) {
        if (exchangeProductId.isEmpty || exchangeQuantity <= 0) {
          throw Exception('برجاء تحديد المنتج البديل والكمية لإتمام الاستبدال');
        }
        if (!productStockState.containsKey(exchangeProductId)) {
          throw Exception('المنتج البديل غير موجود في المخزون');
        }
        final int availStock = productStockState[exchangeProductId]!;
        if (availStock < exchangeQuantity) {
          throw Exception(
            'المخزون المتاح من المنتج البديل ($availStock) أقل من المطلوب ($exchangeQuantity)',
          );
        }

        final ReturnsDynamicList exBatches =
        productBatchesState[exchangeProductId]!;
        exBatches.sort((a, b) {
          final Timestamp tA = (a is Map && a['dateAdded'] is Timestamp)
              ? a['dateAdded'] as Timestamp
              : nowTs;
          final Timestamp tB = (b is Map && b['dateAdded'] is Timestamp)
              ? b['dateAdded'] as Timestamp
              : nowTs;
          return tA.compareTo(tB);
        });

        final ReturnsDynamicList updatedExBatches = [];
        int remainingExToDeduct = exchangeQuantity;

        if (exBatches.isNotEmpty) {
          for (final rawB in exBatches) {
            if (rawB is! Map) continue;
            final ReturnsJsonMap bMap = ReturnsJsonMap.from(rawB);
            final int bQty = _toInt(bMap['quantity']);
            final double bCost = _roundMoney(_toDouble(bMap['costPrice']));
            if (bQty <= 0) continue;

            if (remainingExToDeduct > 0) {
              if (bQty > remainingExToDeduct) {
                bMap['quantity'] = bQty - remainingExToDeduct;
                replacementFifoCost = _roundMoney(
                  replacementFifoCost + (remainingExToDeduct * bCost),
                );
                remainingExToDeduct = 0;
                updatedExBatches.add(bMap);
              } else {
                replacementFifoCost = _roundMoney(
                  replacementFifoCost + (bQty * bCost),
                );
                remainingExToDeduct -= bQty;
              }
            } else {
              updatedExBatches.add(bMap);
            }
          }
          if (remainingExToDeduct > 0) {
            throw Exception(
              'دفعات الـ FIFO للمنتج البديل غير كافية لإتمام الاستبدال',
            );
          }
          productBatchesState[exchangeProductId] = updatedExBatches;
        } else {
          final double fallbackExCost = _roundMoney(
            _toDouble(productRawDataById[exchangeProductId]?['costPrice']),
          );
          replacementFifoCost =
              _roundMoney(fallbackExCost * exchangeQuantity);
        }

        productStockState[exchangeProductId] = availStock - exchangeQuantity;

        final double effectiveExPrice = exchangeUnitPrice > 0
            ? exchangeUnitPrice
            : _roundMoney(
          _toDouble(productRawDataById[exchangeProductId]?['price']),
        );
        replacementTotalSelling =
            _roundMoney(effectiveExPrice * exchangeQuantity);
      }

      // 5. معالجة المسار الخامس: مرتجع توريد رفضه المورد
      bool convertedToOwnedStock = false;
      double convertedStockTotalCost = 0.0;
      DocumentReference? newOwnedProductRef;
      ReturnsJsonMap? newOwnedProductPayload;

      if (resolutionType == pathOnDemandReject) {
        final int unitsToConvert =
        odConvertQuantity > 0 ? odConvertQuantity : (totalReturnedUnits > 0 ? totalReturnedUnits : 1);
        final double unitCostToUse = odConvertUnitCost > 0
            ? odConvertUnitCost
            : (unitsToConvert > 0 && totalCostPriceForRefund > 0
            ? _roundMoney(totalCostPriceForRefund / unitsToConvert)
            : _roundMoney(_toDouble(orderData['totalWholesaleCost']) / unitsToConvert));
        convertedStockTotalCost = _roundMoney(unitCostToUse * unitsToConvert);

        if (onDemandAction == 'convert_to_stock') {
          convertedToOwnedStock = true;
          final ReturnsJsonMap newBatch = {
            'batchId':
            'od_ret_conv_${DateTime.now().millisecondsSinceEpoch}',
            'quantity': unitsToConvert,
            'costPrice': unitCostToUse,
            'supplierName': odSupplierName,
            'supplier': odSupplierName,
            'supplierId': odSupplierId,
            'source': 'on_demand_return_conversion',
            'dateAdded': nowTs,
          };

          if (targetStockProductId.isNotEmpty &&
              productStockState.containsKey(targetStockProductId)) {
            productBatchesState[targetStockProductId]!.add(newBatch);
            productStockState[targetStockProductId] =
                productStockState[targetStockProductId]! + unitsToConvert;
          } else {
            newOwnedProductRef = _firestore.collection('products').doc();
            final String newProdName = odConvertProductName.isNotEmpty
                ? odConvertProductName
                : (updatedOrderItems.isNotEmpty
                ? (updatedOrderItems.first['productName'] ??
                updatedOrderItems.first['name'] ??
                'منتج محوّل من مرتجع توريد')
                .toString()
                : 'منتج محوّل من مرتجع توريد');
            final double sellPriceToUse = odConvertSellingPrice > 0
                ? odConvertSellingPrice
                : _roundMoney(unitCostToUse * 1.2);
            newOwnedProductPayload = {
              'name': newProdName,
              'description':
              'محوّل رسمياً من مرتجع توريد رفضه المورد ($odSupplierName)',
              'price': sellPriceToUse,
              'costPrice': unitCostToUse,
              'category': 'Uncategorized',
              'subCategory': 'General',
              'imageUrl': '',
              'imageUrls': <String>[],
              'inStock': unitsToConvert > 0,
              'isActive': false,
              'stockQuantity': unitsToConvert,
              'batches': [newBatch],
              'convertedFromOnDemandReturnId': returnId,
              'createdAt': nowTs,
              'updatedAt': nowTs,
            };
          }
        }
      }

      // 6. حساب صافي الاسترداد وبناء القيد المحاسبي المزدوج المتوازن 100%
      final double orderSubtotal = _roundMoney(_toDouble(orderData['subtotal']));
      final double orderDiscount =
      _roundMoney(_toDouble(orderData['discountAmount']));
      final double orderTotalSelling = _roundMoney(
        _toDouble(orderData['totalAmount'] ?? orderData['totalPrice']),
      );
      double baseTotalRefund =
      _roundMoney(_toDouble(effectiveReturnData['totalRefund']));

      if (baseTotalRefund <= 0) {
        if (returnedItemsGrossSubtotal > 0) {
          final double ratio = orderSubtotal > 0
              ? (returnedItemsGrossSubtotal / orderSubtotal)
              .clamp(0.0, 1.0)
              .toDouble()
              : 0.0;
          baseTotalRefund = _roundMoney(
            (returnedItemsGrossSubtotal - (orderDiscount * ratio))
                .clamp(0.0, double.infinity)
                .toDouble(),
          );
        } else {
          baseTotalRefund = orderTotalSelling;
        }
      }

      // خصم استرداد فرق الكوبون من المبلغ النقدي المسترد
      final double netRefundAfterClawbacks = _roundMoney(
        (baseTotalRefund - couponClawbackAmount)
            .clamp(0.0, double.infinity)
            .toDouble(),
      );

      double subtotalForRefund = returnedItemsGrossSubtotal >= baseTotalRefund
          ? returnedItemsGrossSubtotal
          : baseTotalRefund;
      if (!isPartial &&
          isFullyReturned &&
          baseTotalRefund == orderTotalSelling &&
          orderSubtotal > 0) {
        subtotalForRefund = orderSubtotal;
      }
      final double discountCreditAmount = _roundMoney(
        (subtotalForRefund - netRefundAfterClawbacks)
            .clamp(0.0, double.infinity)
            .toDouble(),
      );
      if (subtotalForRefund < netRefundAfterClawbacks) {
        subtotalForRefund = netRefundAfterClawbacks;
      }

      final String paymentMethod =
      (orderData['paymentMethod'] ?? '').toString();
      final String paymentAccount =
      _treasuryLabelFromKey(treasuryAccountKey, paymentMethod);
      final String sourceTrack = resolvedOrderIsOnDemand ||
          resolutionType == pathOnDemandReject
          ? 'on_demand'
          : (orderData['sourceTrack'] ?? 'owned_stock').toString();

      final List<ReturnsJsonMap> ledgerEntries = [];
      String ledgerType = isPartial ? 'Partial Refund' : 'Refund';
      String ledgerDescription =
          'اعتماد مرتجع للطلب #${orderData['orderNumber'] ?? orderId}';

      if (resolutionType == pathGoodFifo) {
        ledgerEntries.addAll([
          {
            'account': 'مردودات المبيعات',
            'debit': subtotalForRefund,
            'credit': 0.0,
          },
          if (netRefundAfterClawbacks > 0)
            {
              'account': paymentAccount,
              'debit': 0.0,
              'credit': netRefundAfterClawbacks,
            },
          if (discountCreditAmount > 0)
            {
              'account': 'الخصم المسموح به / استرداد كوبون',
              'debit': 0.0,
              'credit': discountCreditAmount,
            },
          if (totalCostPriceForRefund > 0) ...[
            {
              'account': 'المخزون',
              'debit': totalCostPriceForRefund,
              'credit': 0.0,
            },
            {
              'account': 'تكلفة البضاعة المباعة',
              'debit': 0.0,
              'credit': totalCostPriceForRefund,
            },
          ],
        ]);
      } else if (resolutionType == pathDamaged) {
        ledgerType = 'Damaged Return';
        final String costDebitAccount = damagedAction == 'supplier_rma'
            ? 'مطالبات موردين RMA (${inferredSupplierName.isNotEmpty ? inferredSupplierName : 'المورد'})'
            : 'مصروف توالف وهالك مخزون';
        ledgerDescription =
        'مرتجع تالف/عيب (${damagedAction == 'supplier_rma' ? 'تحميل RMA على المورد' : 'مصروف توالف'}) — طلب #${orderData['orderNumber'] ?? orderId}';

        ledgerEntries.addAll([
          {
            'account': 'مردودات المبيعات (تالف)',
            'debit': subtotalForRefund,
            'credit': 0.0,
          },
          if (netRefundAfterClawbacks > 0)
            {
              'account': paymentAccount,
              'debit': 0.0,
              'credit': netRefundAfterClawbacks,
            },
          if (discountCreditAmount > 0)
            {
              'account': 'الخصم المسموح به / استرداد كوبون',
              'debit': 0.0,
              'credit': discountCreditAmount,
            },
          if (totalCostPriceForRefund > 0) ...[
            {
              'account': costDebitAccount,
              'debit': totalCostPriceForRefund,
              'credit': 0.0,
            },
            {
              'account': 'تكلفة البضاعة المباعة',
              'debit': 0.0,
              'credit': totalCostPriceForRefund,
            },
          ],
        ]);
      } else if (resolutionType == pathExchange) {
        ledgerType = 'Exchange';
        exchangeDiffAmount =
            _roundMoney(replacementTotalSelling - netRefundAfterClawbacks);
        ledgerDescription =
        'استبدال منتج بالطلب #${orderData['orderNumber'] ?? orderId} بـ "$exchangeProductName" (فرق السعر: ${exchangeDiffAmount.toStringAsFixed(2)})';

        if (exchangeDiffAmount > 0) {
          ledgerEntries.addAll([
            {
              'account': paymentAccount,
              'debit': exchangeDiffAmount,
              'credit': 0.0,
            },
            {
              'account': 'إيرادات فروق الاستبدال',
              'debit': 0.0,
              'credit': exchangeDiffAmount,
            },
          ]);
        } else if (exchangeDiffAmount < 0) {
          final double refundDiff = _roundMoney(exchangeDiffAmount.abs());
          ledgerEntries.addAll([
            {
              'account': 'مردودات فروق الاستبدال',
              'debit': refundDiff,
              'credit': 0.0,
            },
            {
              'account': paymentAccount,
              'debit': 0.0,
              'credit': refundDiff,
            },
          ]);
        }

        if (totalCostPriceForRefund > 0) {
          ledgerEntries.addAll([
            {
              'account': exchangeReturnedIsGood
                  ? 'المخزون'
                  : 'مصروف توالف (استبدال تالف)',
              'debit': totalCostPriceForRefund,
              'credit': 0.0,
            },
            {
              'account': 'تكلفة البضاعة المباعة',
              'debit': 0.0,
              'credit': totalCostPriceForRefund,
            },
          ]);
        }

        if (replacementFifoCost > 0) {
          ledgerEntries.addAll([
            {
              'account': 'تكلفة البضاعة المباعة (استبدال)',
              'debit': replacementFifoCost,
              'credit': 0.0,
            },
            {
              'account': 'المخزون',
              'debit': 0.0,
              'credit': replacementFifoCost,
            },
          ]);
        }
      } else if (resolutionType == pathRts) {
        ledgerType = 'RTS Return';
        final double orderDeposit =
        _roundMoney(_toDouble(orderData['depositAmount']));
        ledgerDescription =
        'مرتجع رفض استلام (RTS) — طلب #${orderData['orderNumber'] ?? orderId} (خسارة شحن: ${rtsShippingLoss.toStringAsFixed(2)})';

        if (totalCostPriceForRefund > 0) {
          ledgerEntries.addAll([
            {
              'account': 'المخزون',
              'debit': totalCostPriceForRefund,
              'credit': 0.0,
            },
            {
              'account': 'تكلفة البضاعة المباعة',
              'debit': 0.0,
              'credit': totalCostPriceForRefund,
            },
          ]);
        }

        if (rtsShippingLoss > 0) {
          ledgerEntries.addAll([
            {
              'account': 'خسائر شحن ومرتجعات (RTS)',
              'debit': rtsShippingLoss,
              'credit': 0.0,
            },
            {
              'account': paymentAccount,
              'debit': 0.0,
              'credit': rtsShippingLoss,
            },
          ]);
        }

        if (orderDeposit > 0 && rtsDepositAction == 'forfeit') {
          ledgerEntries.addAll([
            {
              'account': 'عربون عملاء تحت التسوية (التزام)',
              'debit': orderDeposit,
              'credit': 0.0,
            },
            {
              'account': 'إيراد مصادرة عربون (تغطية RTS)',
              'debit': 0.0,
              'credit': orderDeposit,
            },
          ]);
        } else if (orderDeposit > 0 && rtsDepositAction == 'refund') {
          ledgerEntries.addAll([
            {
              'account': 'عربون عملاء تحت التسوية (التزام)',
              'debit': orderDeposit,
              'credit': 0.0,
            },
            {
              'account': paymentAccount,
              'debit': 0.0,
              'credit': orderDeposit,
            },
          ]);
        }
      } else if (resolutionType == pathOnDemandReject) {
        ledgerType = 'On-Demand Return';
        ledgerDescription = convertedToOwnedStock
            ? 'مرتجع توريد رفضه المورد ($odSupplierName) — تم تحويله رسمياً لدفعة مخزون FIFO'
            : 'مرتجع توريد — تحميل التكلفة على المورد ($odSupplierName)';

        if (netRefundAfterClawbacks > 0) {
          ledgerEntries.addAll([
            {
              'account': 'مردودات مبيعات التوريد',
              'debit': netRefundAfterClawbacks,
              'credit': 0.0,
            },
            {
              'account': paymentAccount,
              'debit': 0.0,
              'credit': netRefundAfterClawbacks,
            },
          ]);
        }

        if (convertedStockTotalCost > 0) {
          ledgerEntries.addAll([
            {
              'account': convertedToOwnedStock
                  ? 'المخزون'
                  : 'المورد: $odSupplierName',
              'debit': convertedStockTotalCost,
              'credit': 0.0,
            },
            {
              'account': 'تكلفة بضاعة التوريد (مرتجع)',
              'debit': 0.0,
              'credit': convertedStockTotalCost,
            },
          ]);
        }
      }

      double totalDebit = 0.0;
      double totalCredit = 0.0;
      for (final entry in ledgerEntries) {
        totalDebit = _roundMoney(totalDebit + _toDouble(entry['debit']));
        totalCredit = _roundMoney(totalCredit + _toDouble(entry['credit']));
      }

      // 7. تنفيذ جميع عمليات الكتابة الذرية داخل نفس المعاملة
      for (final productId in productStockState.keys) {
        final int newStock = productStockState[productId]!;
        final int damagedAdd = productDamagedDelta[productId] ?? 0;
        final ReturnsJsonMap productUpdates = {
          'batches': productBatchesState[productId] ?? const [],
          'stockQuantity': newStock,
          'inStock': newStock > 0,
          'updatedAt': nowTs,
        };
        if (damagedAdd > 0) {
          productUpdates['damagedStockQuantity'] =
              FieldValue.increment(damagedAdd);
        }
        transaction.update(
          _firestore.collection('products').doc(productId),
          productUpdates,
        );
      }

      if (newOwnedProductRef != null && newOwnedProductPayload != null) {
        transaction.set(newOwnedProductRef, newOwnedProductPayload);
      }

      if (rmaSupplierRef != null &&
          rmaSupplierSnap != null &&
          rmaSupplierSnap.exists &&
          totalCostPriceForRefund > 0) {
        transaction.update(rmaSupplierRef, {
          'balance': FieldValue.increment(totalCostPriceForRefund),
          'updatedAt': nowTs,
        });
      }

      if (odSupplierRef != null &&
          odSupplierSnap != null &&
          odSupplierSnap.exists &&
          convertedStockTotalCost > 0) {
        transaction.update(odSupplierRef, {
          'payableBalance': FieldValue.increment(-convertedStockTotalCost),
          'updatedAt': nowTs,
        });
      }

      // خصم الكاش باك المسترد من محفظة العميل
      if (cashbackClawbackAmount > 0 &&
          userRef != null &&
          userSnap != null &&
          userSnap.exists &&
          userSnap.data() is Map) {
        final ReturnsJsonMap userData =
        ReturnsJsonMap.from(userSnap.data() as Map);
        final double currentWallet =
        _roundMoney(_toDouble(userData['cashbackBalance']));
        final double newWallet = _roundMoney(
          (currentWallet - cashbackClawbackAmount)
              .clamp(0.0, double.infinity)
              .toDouble(),
        );
        transaction.update(userRef, {'cashbackBalance': newWallet});
      }

      if (ledgerEntries.isNotEmpty) {
        final DocumentReference ledgerRef =
        _firestore.collection('ledger_entries').doc();
        transaction.set(ledgerRef, {
          'id': ledgerRef.id,
          'returnId': returnId,
          'orderId': orderId,
          'orderNumber': orderData['orderNumber'] ?? '',
          'userId': userId,
          'date': nowTs,
          'timestamp': nowTs,
          'type': ledgerType,
          'resolutionType': resolutionType,
          'sourceTrack': sourceTrack,
          'treasuryAccount': treasuryAccountKey.isNotEmpty
              ? treasuryAccountKey
              : 'cash_drawer',
          'expenseCategory': resolutionType == pathRts ? 'shipping_rts' : '',
          'isPartial': isPartial,
          'exchangeDiffAmount': exchangeDiffAmount,
          'cashbackClawbackAmount': cashbackClawbackAmount,
          'couponClawbackAmount': couponClawbackAmount,
          'convertedToOwnedStock': convertedToOwnedStock,
          'description': ledgerDescription,
          'entries': ledgerEntries,
          'totalDebit': totalDebit,
          'totalCredit': totalCredit,
        });
      }

      // تسجيل قيد موازٍ في on_demand_ledger للمسار الخامس (مرتجع التوريد)
      if (resolutionType == pathOnDemandReject) {
        final DocumentReference odLedgerRef =
        _firestore.collection('on_demand_ledger').doc();
        transaction.set(odLedgerRef, {
          'id': odLedgerRef.id,
          'returnId': returnId,
          'orderId': orderId,
          'supplierId': odSupplierId,
          'supplierName': odSupplierName,
          'type': convertedToOwnedStock
              ? 'return_converted_to_owned_stock'
              : 'supplier_return_deduction',
          'amount': convertedStockTotalCost,
          'refundAmount': netRefundAfterClawbacks,
          'convertedToOwnedStock': convertedToOwnedStock,
          'description': ledgerDescription,
          'createdAt': nowTs,
        });
      }

      if (orderRef != null && orderSnap != null && orderSnap.exists) {
        String nextOrderStatus;
        if (resolutionType == pathRts) {
          nextOrderStatus = 'RTS';
        } else if (resolutionType == pathExchange) {
          nextOrderStatus = 'Exchanged';
        } else {
          nextOrderStatus = isFullyReturned ? 'Returned' : 'Partially Returned';
        }

        transaction.update(orderRef, {
          if (updatedOrderItems.isNotEmpty) itemsFieldKey: updatedOrderItems,
          'status': nextOrderStatus,
          'lastReturnResolutionType': resolutionType,
          'updatedAt': nowTs,
        });
      }

      transaction.update(returnRef, {
        'status': 'Approved',
        'resolutionType': resolutionType,
        'damagedAction': resolutionType == pathDamaged ? damagedAction : '',
        'exchangeProductId':
        resolutionType == pathExchange ? exchangeProductId : '',
        'exchangeProductName':
        resolutionType == pathExchange ? exchangeProductName : '',
        'exchangeDiffAmount': exchangeDiffAmount,
        'rtsShippingLoss': rtsShippingLoss,
        'rtsDepositAction': resolutionType == pathRts ? rtsDepositAction : '',
        'cashbackClawbackAmount': cashbackClawbackAmount,
        'couponClawbackAmount': couponClawbackAmount,
        'convertedToOwnedStock': convertedToOwnedStock,
        'verifiedSerialNumbers': verifiedSerialNumbers,
        'netRefundPaid': resolutionType == pathExchange
            ? (exchangeDiffAmount < 0 ? exchangeDiffAmount.abs() : 0.0)
            : (resolutionType == pathRts ? 0.0 : netRefundAfterClawbacks),
        'treasuryAccount': treasuryAccountKey,
        'approvedAt': nowTs,
        'approvedBy': _auth.currentUser?.email ?? 'admin',
      });
    });
  }

  /// تحويل مباشر لمرتجع توريد رفضه المورد إلى دفعة مخزون FIFO (يمكن استدعاؤها من شاشة أوردرات التوريد)
  Future<void> convertOnDemandReturnToOwnedStock({
    required String onDemandOrderId,
    required String productName,
    required int quantity,
    required double actualUnitCost,
    required double sellingPrice,
    required String supplierId,
    required String supplierName,
    String? targetStockProductId,
  }) async {
    if (quantity <= 0 || actualUnitCost <= 0) {
      throw Exception('بيانات الكمية والتكلفة غير صالحة للتحويل للمخزون');
    }

    final Timestamp nowTs = Timestamp.now();
    final double totalCost = _roundMoney(quantity * actualUnitCost);
    final ReturnsJsonMap newBatch = {
      'batchId': 'od_stock_conv_${DateTime.now().millisecondsSinceEpoch}',
      'quantity': quantity,
      'costPrice': _roundMoney(actualUnitCost),
      'supplierName': supplierName,
      'supplier': supplierName,
      'supplierId': supplierId,
      'source': 'on_demand_return_conversion',
      'dateAdded': nowTs,
    };

    await _firestore.runTransaction((tx) async {
      DocumentSnapshot? targetSnap;
      DocumentReference? targetRef;
      if (targetStockProductId != null && targetStockProductId.trim().isNotEmpty) {
        targetRef =
            _firestore.collection('products').doc(targetStockProductId.trim());
        targetSnap = await tx.get(targetRef);
      }

      if (targetRef != null &&
          targetSnap != null &&
          targetSnap.exists &&
          targetSnap.data() is Map) {
        final ReturnsJsonMap pData =
        ReturnsJsonMap.from(targetSnap.data() as Map);
        final Object? rawB = pData['batches'];
        final ReturnsDynamicList batches =
        rawB is List ? ReturnsDynamicList.from(rawB) : [];
        batches.add(newBatch);
        final int newStock = _toInt(pData['stockQuantity']) + quantity;
        tx.update(targetRef, {
          'batches': batches,
          'stockQuantity': newStock,
          'inStock': newStock > 0,
          'updatedAt': nowTs,
        });
      } else {
        final DocumentReference newRef = _firestore.collection('products').doc();
        tx.set(newRef, {
          'name': productName.trim().isEmpty
              ? 'منتج محوّل من توريد'
              : productName.trim(),
          'description': 'محوّل من مرتجع توريد رفضه المورد ($supplierName)',
          'price': _roundMoney(
            sellingPrice > 0 ? sellingPrice : actualUnitCost * 1.2,
          ),
          'costPrice': _roundMoney(actualUnitCost),
          'category': 'Uncategorized',
          'subCategory': 'General',
          'imageUrl': '',
          'imageUrls': <String>[],
          'inStock': true,
          'isActive': false,
          'stockQuantity': quantity,
          'batches': [newBatch],
          'convertedFromOnDemandOrderId': onDemandOrderId,
          'createdAt': nowTs,
          'updatedAt': nowTs,
        });
      }

      final DocumentReference ledgerRef =
      _firestore.collection('ledger_entries').doc();
      tx.set(ledgerRef, {
        'id': ledgerRef.id,
        'orderId': onDemandOrderId,
        'date': nowTs,
        'timestamp': nowTs,
        'type': 'on_demand_return_to_stock',
        'sourceTrack': 'owned_stock',
        'convertedToOwnedStock': true,
        'amount': totalCost,
        'totalDebit': totalCost,
        'totalCredit': totalCost,
        'description':
        'تحويل مرتجع توريد ($productName × $quantity) إلى دفعة مخزون FIFO بتكلفته الفعلية',
        'entries': [
          {'account': 'المخزون', 'debit': totalCost, 'credit': 0.0},
          {
            'account': 'مرتجعات توريد محوّلة للمخزون',
            'debit': 0.0,
            'credit': totalCost,
          },
        ],
      });

      final DocumentReference odLedgerRef =
      _firestore.collection('on_demand_ledger').doc();
      tx.set(odLedgerRef, {
        'id': odLedgerRef.id,
        'orderId': onDemandOrderId,
        'supplierId': supplierId,
        'supplierName': supplierName,
        'type': 'return_converted_to_owned_stock',
        'amount': totalCost,
        'convertedToOwnedStock': true,
        'description':
        'تحويل مرتجع التوريد ($productName × $quantity) للمخزون الخاص',
        'createdAt': nowTs,
      });
    });
  }

  Future<void> rejectReturn(String returnId, String orderId) async {
    await _firestore.runTransaction((transaction) async {
      final DocumentReference returnRef =
      _firestore.collection('return_requests').doc(returnId);
      final DocumentReference orderRef =
      _firestore.collection('orders').doc(orderId);

      final DocumentSnapshot returnSnap = await transaction.get(returnRef);
      if (!returnSnap.exists || returnSnap.data() is! Map) {
        throw Exception('طلب الإرجاع غير موجود');
      }
      final ReturnsJsonMap returnData =
      ReturnsJsonMap.from(returnSnap.data() as Map);
      if ((returnData['status'] ?? '') != 'Pending Approval') {
        throw Exception('تمت معالجة طلب الإرجاع هذا مسبقاً');
      }

      final DocumentSnapshot orderSnap = await transaction.get(orderRef);
      String restoredStatus = 'Delivered';
      if (orderSnap.exists && orderSnap.data() is Map) {
        final ReturnsJsonMap orderData =
        ReturnsJsonMap.from(orderSnap.data() as Map);
        final Object? rawItems = orderData['items'] ?? orderData['cartItems'];
        final ReturnsDynamicList items =
        rawItems is List ? ReturnsDynamicList.from(rawItems) : [];
        final bool hasPreviousReturns = items.any((item) {
          if (item is! Map) return false;
          return _toInt(item['returnedQuantity']) > 0;
        });
        if (hasPreviousReturns) {
          restoredStatus = 'Partially Returned';
        }
      }

      transaction.update(returnRef, {
        'status': 'Rejected',
        'rejectedAt': Timestamp.now(),
        'rejectedBy': _auth.currentUser?.email ?? 'admin',
      });

      if (orderSnap.exists) {
        transaction.update(orderRef, {'status': restoredStatus});
      }
    });
  }
}