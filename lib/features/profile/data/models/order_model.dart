import 'package:cloud_firestore/cloud_firestore.dart';

class OrderItemModel {
  final String productId;
  final String name;
  final String imageUrl;
  final double unitPrice; // 💰 سعر البيع للقطعة
  final double costPrice; // 🚀 الإضافة المطلوبة للـ FIFO: سعر تكلفة/شراء القطعة الفعلي من المخزن
  final int quantity;
  final double totalCost;
  final int returnedQuantity; // 👈 التعديل: إضافة الكمية المرتجعة

  OrderItemModel({
    required this.productId,
    required this.name,
    required this.imageUrl,
    required this.unitPrice,
    this.costPrice = 0.0, // 👈 تم الإضافة هنا
    required this.quantity,
    required this.totalCost,
    this.returnedQuantity = 0, // 👈 التعديل: القيمة الافتراضية
  });

  factory OrderItemModel.fromJson(Map<String, dynamic> json) {
    return OrderItemModel(
      productId: json['productId'] ?? json['id'] ?? '',
      name: json['name'] ?? '',
      imageUrl: json['imageUrl'] ?? '',
      unitPrice: (json['unitPrice'] ?? json['price'] ?? 0.0).toDouble(),
      costPrice: (json['costPrice'] ?? 0.0).toDouble(), // 👈 القراءة من الفايربيس
      quantity: (json['quantity'] ?? 1).toInt(),
      totalCost: (json['totalCost'] ?? 0.0).toDouble(),
      returnedQuantity: (json['returnedQuantity'] ?? 0).toInt(), // 👈 التعديل: القراءة من الفايربيز
    );
  }

  Map<String, dynamic> toJson() {
    return {
      'productId': productId,
      'name': name,
      'imageUrl': imageUrl,
      'unitPrice': unitPrice,
      'costPrice': costPrice, // 👈 الحفظ في الفايربيس
      'quantity': quantity,
      'totalCost': totalCost,
      'returnedQuantity': returnedQuantity, // 👈 التعديل: الحفظ في الفايربيز
    };
  }
}

class OrderModel {
  final String id;
  final int orderNumber;
  final String userId;
  final List<OrderItemModel> items;
  final double subtotal;
  final double discountAmount;
  final double totalPrice;
  final String phone;
  final String address;
  final String paymentMethod;
  final DateTime orderDate;
  final String status;

  DateTime get date => orderDate;

  OrderModel({
    required this.id,
    this.orderNumber = 0,
    required this.userId,
    required this.items,
    required this.subtotal,
    required this.discountAmount,
    required this.totalPrice,
    required this.phone,
    required this.address,
    required this.paymentMethod,
    required this.orderDate,
    required this.status,
  });

  factory OrderModel.fromJson(Map<String, dynamic> json, String documentId) {
    var rawItems = json['items'] ?? json['cartItems'] ?? [];
    List<OrderItemModel> parsedItems = [];
    if (rawItems is List) {
      parsedItems = rawItems
          .map((item) => OrderItemModel.fromJson(item as Map<String, dynamic>))
          .toList();
    }

    double resolvedTotal = 0.0;
    if (json['totalPrice'] != null) {
      resolvedTotal = (json['totalPrice'] as num).toDouble();
    } else if (json['totalAmount'] != null) {
      resolvedTotal = (json['totalAmount'] as num).toDouble();
    }

    double resolvedSubtotal = (json['subtotal'] as num?)?.toDouble() ?? resolvedTotal;
    double resolvedDiscount = (json['discountAmount'] as num?)?.toDouble() ?? 0.0;

    String resolvedPhone = json['phone'] ?? '';
    String resolvedAddress = json['address'] ?? '';

    if (json['shippingAddress'] is Map) {
      final shipping = json['shippingAddress'] as Map<String, dynamic>;
      if (resolvedPhone.isEmpty) resolvedPhone = shipping['phone'] ?? '';
      if (resolvedAddress.isEmpty) resolvedAddress = shipping['address'] ?? '';
    }

    DateTime resolvedDate = DateTime.now();
    if (json['orderDate'] is Timestamp) {
      resolvedDate = (json['orderDate'] as Timestamp).toDate();
    } else if (json['createdAt'] is Timestamp) {
      resolvedDate = (json['createdAt'] as Timestamp).toDate();
    } else if (json['orderDate'] is String) {
      resolvedDate = DateTime.tryParse(json['orderDate']) ?? DateTime.now();
    }

    // 🚀 الفلتر الذكي: حل مشكلة الـ NoSuchMethodError (الدمج بين الأونلاين والكاشير)
    int resolvedOrderNumber = 0;
    if (json['orderNumber'] != null) {
      if (json['orderNumber'] is num) {
        resolvedOrderNumber = (json['orderNumber'] as num).toInt();
      } else if (json['orderNumber'] is String) {
        // استخراج الأرقام فقط من الفواتير النصية (مثل POS-912781)
        String numericPart = json['orderNumber'].toString().replaceAll(RegExp(r'[^0-9]'), '');
        resolvedOrderNumber = int.tryParse(numericPart) ?? 0;
      }
    }

    return OrderModel(
      id: documentId,
      orderNumber: resolvedOrderNumber,
      userId: json['userId'] ?? '',
      items: parsedItems,
      subtotal: resolvedSubtotal,
      discountAmount: resolvedDiscount,
      totalPrice: resolvedTotal,
      phone: resolvedPhone.isNotEmpty ? resolvedPhone : 'غير محدد',
      address: resolvedAddress.isNotEmpty ? resolvedAddress : 'غير محدد',
      paymentMethod: json['paymentMethod'] ?? 'Cash',
      orderDate: resolvedDate,
      status: json['status'] ?? 'Pending',
    );
  }

  Map<String, dynamic> toJson() {
    return {
      'orderNumber': orderNumber,
      'userId': userId,
      'items': items.map((i) => i.toJson()).toList(),
      'subtotal': subtotal,
      'discountAmount': discountAmount,
      'totalPrice': totalPrice,
      'phone': phone,
      'address': address,
      'paymentMethod': paymentMethod,
      'orderDate': Timestamp.fromDate(orderDate),
      'status': status,
    };
  }
}