import 'package:cloud_firestore/cloud_firestore.dart';

typedef _JsonMap = Map<String, dynamic>;
typedef _StringList = List<String>;

class PurchaseService {
  final FirebaseFirestore _firestore = FirebaseFirestore.instance;
  static const String _suppliersCollection = 'suppliers';

  double _toDouble(dynamic value, {double fallback = 0.0}) {
    if (value == null) return fallback;
    if (value is num) return value.toDouble();
    return double.tryParse(value.toString().trim()) ?? fallback;
  }

  int _toInt(dynamic value, {int fallback = 1}) {
    if (value == null) return fallback;
    if (value is num) return value.toInt();
    return int.tryParse(value.toString().trim()) ?? fallback;
  }

  double _roundMoney(double val) {
    if (!val.isFinite) return 0.0;
    return (val * 100).round() / 100.0;
  }

  String _normalizePhone(String raw) {
    return raw
        .replaceAll(RegExp(r'[\u200E\u200F\u202A-\u202E\s\-\(\)+]'), '')
        .trim();
  }

  /// دالة ترحيل الفاتورة المعتمدة (تحديث المخزون، تحديث رصيد المورد في جدول الموردين، تسجيل القيود، وأرشفة الفاتورة)
  Future<void> processApprovedInvoice({
    required String supplierName,
    required String invoiceNumber,
    required DateTime invoiceDate,
    required List<_JsonMap> items,
    String source = 'manual',
    String supplierPhone = '',
    double discountAmount = 0.0,
    double taxAmount = 0.0,
    double? netPayableOverride,
  }) async {
    WriteBatch batch = _firestore.batch();
    double grossInvoiceAmount = 0.0;
    final List<_JsonMap> archivedItems = [];

    final String cleanSupplierName =
    supplierName.trim().isEmpty ? 'مورد عام' : supplierName.trim();
    final String cleanPhone = _normalizePhone(supplierPhone);
    final String cleanInvoiceNo =
    invoiceNumber.trim().isEmpty ? 'INV-AUTO' : invoiceNumber.trim();
    final Timestamp firestoreInvoiceDate = Timestamp.fromDate(invoiceDate);

    for (var item in items) {
      final String name =
      (item['mappedName'] ?? item['rawAiName'] ?? 'Unknown Product')
          .toString()
          .trim();
      final int rawQty = _toInt(item['qty'], fallback: 1);
      final double unitPrice = _toDouble(item['price'], fallback: 0.0);
      int conversionFactor = _toInt(item['conversionFactor'], fallback: 1);
      if (conversionFactor <= 0) conversionFactor = 1;

      final double rawSell = _toDouble(
        item['sellingPrice'],
        fallback: (unitPrice / conversionFactor) * 1.25,
      );
      final double sellingPrice = _roundMoney(rawSell);
      final String mainCategory =
      (item['mainCategory'] ?? 'Computers & Systems').toString();
      final String subCategory = (item['subCategory'] ?? 'Laptops').toString();

      final int totalPieces = rawQty * conversionFactor;
      final double costPerPiece = _roundMoney(unitPrice / conversionFactor);
      final double itemTotalCost = _roundMoney(rawQty * unitPrice);
      grossInvoiceAmount = _roundMoney(grossInvoiceAmount + itemTotalCost);

      final String batchId =
          'batch_${cleanInvoiceNo}_${DateTime.now().millisecondsSinceEpoch}_${archivedItems.length}';
      final _JsonMap newBatchData = {
        'batchId': batchId,
        'quantity': totalPieces,
        'costPrice': costPerPiece,
        'supplier': cleanSupplierName,
        'dateAdded': firestoreInvoiceDate,
      };

      archivedItems.add({
        'productName': name,
        'quantity': rawQty,
        'conversionFactor': conversionFactor,
        'totalPieces': totalPieces,
        'unitPrice': _roundMoney(unitPrice),
        'costPerPiece': costPerPiece,
        'sellingPrice': sellingPrice,
        'totalCost': itemTotalCost,
        'category': mainCategory,
        'subCategory': subCategory,
      });

      _StringList imageUrls = [];
      if (item['imageUrls'] != null && item['imageUrls'] is List) {
        imageUrls = (item['imageUrls'] as List)
            .map((e) => e?.toString().trim() ?? '')
            .where((u) => u.isNotEmpty)
            .toList();
      }

      String? mappedId = item['mappedId']?.toString().trim();
      if (mappedId == null || mappedId.isEmpty) {
        var querySnap = await _firestore
            .collection('products')
            .where('name', isEqualTo: name)
            .limit(1)
            .get();
        if (querySnap.docs.isNotEmpty) {
          mappedId = querySnap.docs.first.id;
        }
      }

      if (mappedId != null && mappedId.isNotEmpty) {
        DocumentReference productRef =
        _firestore.collection('products').doc(mappedId);
        final _JsonMap updateData = {
          'batches': FieldValue.arrayUnion([newBatchData]),
          'stockQuantity': FieldValue.increment(totalPieces),
          'inStock': totalPieces > 0,
          'costPrice': costPerPiece,
          'updatedAt': FieldValue.serverTimestamp(),
        };
        if (sellingPrice > 0) {
          updateData['price'] = sellingPrice;
        }
        if (imageUrls.isNotEmpty) {
          updateData['imageUrl'] = imageUrls.first;
          updateData['imageUrls'] = FieldValue.arrayUnion(imageUrls);
        }
        batch.update(productRef, updateData);
      } else {
        DocumentReference newProductRef = _firestore.collection('products').doc();
        batch.set(newProductRef, {
          'name': name,
          'description':
          'Added via purchase invoice #$cleanInvoiceNo from supplier: $cleanSupplierName',
          'price': sellingPrice,
          'costPrice': costPerPiece,
          'category': mainCategory,
          'subCategory': subCategory,
          'imageUrl': imageUrls.isNotEmpty ? imageUrls.first : '',
          'imageUrls': imageUrls,
          'images': <_StringList>[].isEmpty ? <String>[] : <String>[],
          'variations': <dynamic>[],
          'inStock': totalPieces > 0,
          'isActive': false,
          'stockQuantity': totalPieces,
          'batches': [newBatchData],
          'createdAt': FieldValue.serverTimestamp(),
        });
      }
    }

    final double safeDiscount =
    _roundMoney(discountAmount.clamp(0.0, grossInvoiceAmount));
    final double safeTax = _roundMoney(taxAmount < 0 ? 0.0 : taxAmount);
    final double computedNet =
    _roundMoney((grossInvoiceAmount - safeDiscount) + safeTax);
    final double finalInvoiceAmount =
    netPayableOverride != null && netPayableOverride > 0
        ? _roundMoney(netPayableOverride)
        : computedNet;

    String supplierId = '';
    DocumentSnapshot? existingSupDoc;
    final byNameSnap = await _firestore
        .collection(_suppliersCollection)
        .where('name', isEqualTo: cleanSupplierName)
        .limit(1)
        .get();
    if (byNameSnap.docs.isNotEmpty) {
      existingSupDoc = byNameSnap.docs.first;
    } else if (cleanPhone.length >= 7) {
      final byPhoneSnap = await _firestore
          .collection(_suppliersCollection)
          .where('phone', isEqualTo: cleanPhone)
          .limit(1)
          .get();
      if (byPhoneSnap.docs.isNotEmpty) {
        existingSupDoc = byPhoneSnap.docs.first;
      }
    }

    if (existingSupDoc != null) {
      supplierId = existingSupDoc.id;
      final _JsonMap supUpdate = {
        'balance': FieldValue.increment(-finalInvoiceAmount),
        'updatedAt': FieldValue.serverTimestamp(),
      };
      if (cleanPhone.isNotEmpty) {
        final existingPhone =
            (existingSupDoc.data() as _JsonMap?)?['phone']
                ?.toString()
                .trim() ??
                '';
        if (existingPhone.isEmpty) {
          supUpdate['phone'] = cleanPhone;
        }
      }
      batch.update(existingSupDoc.reference, supUpdate);
    } else {
      DocumentReference newSupplierRef =
      _firestore.collection(_suppliersCollection).doc();
      supplierId = newSupplierRef.id;
      batch.set(newSupplierRef, {
        'id': supplierId,
        'name': cleanSupplierName,
        'phone': cleanPhone,
        'type': 'supplier',
        'supplierMode': 'stock',
        'balance': -finalInvoiceAmount,
        'createdAt': firestoreInvoiceDate,
      });
    }

    DocumentReference ledgerRef = _firestore.collection('ledger_entries').doc();
    final int numericInvoiceNo =
        int.tryParse(cleanInvoiceNo.replaceAll(RegExp(r'[^0-9]'), '')) ?? 1000;
    batch.set(ledgerRef, {
      'date': firestoreInvoiceDate,
      'timestamp': firestoreInvoiceDate,
      'type': 'purchase',
      'transactionType': 'purchase_invoice',
      'sourceTrack': 'owned_stock',
      'partnerId': supplierId,
      'accountId': supplierId,
      'partnerName': cleanSupplierName,
      'orderId': cleanInvoiceNo,
      'orderNumber': numericInvoiceNo,
      'supplierId': supplierId,
      'supplierName': cleanSupplierName,
      'amount': finalInvoiceAmount,
      'totalDebit': finalInvoiceAmount,
      'totalCredit': finalInvoiceAmount,
      'description':
      'فاتورة مشتريات #$cleanInvoiceNo — $cleanSupplierName (${archivedItems.length} أصناف)',
      'entries': [
        {'account': 'المخزون', 'debit': finalInvoiceAmount, 'credit': 0.0},
        {
          'account': 'المورد: $cleanSupplierName',
          'debit': 0.0,
          'credit': finalInvoiceAmount,
        },
      ],
    });

    DocumentReference purchaseInvoiceRef = _firestore.collection('purchases').doc();
    batch.set(purchaseInvoiceRef, {
      'invoiceId': purchaseInvoiceRef.id,
      'invoiceNumber': cleanInvoiceNo,
      'supplierId': supplierId,
      'supplierName': cleanSupplierName,
      'date': firestoreInvoiceDate,
      'grossAmount': grossInvoiceAmount,
      'discountAmount': safeDiscount,
      'taxAmount': safeTax,
      'totalAmount': finalInvoiceAmount,
      'itemCount': items.length,
      'items': archivedItems,
      'status': 'approved',
      'source': source,
    });

    await batch.commit();
  }
}