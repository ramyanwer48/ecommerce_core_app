import 'package:flutter/material.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import '../../../core/localization/locale_cubit.dart';

class ShippingCompaniesScreen extends StatefulWidget {
  const ShippingCompaniesScreen({super.key});

  @override
  State<ShippingCompaniesScreen> createState() => _ShippingCompaniesScreenState();
}

class _ShippingCompaniesScreenState extends State<ShippingCompaniesScreen> {
  final FirebaseFirestore _firestore = FirebaseFirestore.instance;
  final FirebaseAuth _auth = FirebaseAuth.instance;
  final Color primaryNavy = const Color(0xFF0D1B2A);
  final Color brandOrange = Colors.orange.shade600;

  String _searchQuery = '';

  void _handleBackNavigation(BuildContext context) {
    if (Navigator.canPop(context)) {
      Navigator.pop(context);
    } else {
      Navigator.pushReplacementNamed(context, '/admin');
    }
  }

  // نافذة منبثقة تؤكد النجاح بألوان الهوية
  void _showSuccessDialog() {
    final bool isArabic = context.isArabicRead;
    showDialog(
      context: context,
      builder: (dialogContext) => Directionality(
        textDirection: isArabic ? TextDirection.rtl : TextDirection.ltr,
        child: AlertDialog(
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
          title: Row(
            children: [
              Container(
                padding: const EdgeInsets.all(8),
                decoration: BoxDecoration(
                  color: Colors.green.withValues(alpha: 0.1),
                  shape: BoxShape.circle,
                ),
                child: const Icon(Icons.check_circle_rounded, color: Colors.green, size: 28),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Text(
                  isArabic ? 'تمت الإضافة بنجاح' : 'Added Successfully',
                  style: TextStyle(
                    color: primaryNavy,
                    fontWeight: FontWeight.bold,
                    fontFamily: 'Cairo',
                    fontSize: 18,
                  ),
                ),
              ),
            ],
          ),
          content: Text(
            isArabic
                ? 'تم تسجيل جهة الشحن أو المندوب بنجاح وأصبح جاهزاً للاستخدام في البوالص.'
                : 'The shipping company or courier has been registered and is ready for waybills.',
            style: const TextStyle(fontFamily: 'Cairo', fontSize: 14, color: Colors.black87),
          ),
          actions: [
            ElevatedButton(
              style: ElevatedButton.styleFrom(
                backgroundColor: primaryNavy,
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
              ),
              onPressed: () => Navigator.pop(dialogContext),
              child: Text(
                isArabic ? 'حسناً' : 'OK',
                style: const TextStyle(
                  color: Colors.white,
                  fontFamily: 'Cairo',
                  fontWeight: FontWeight.bold,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  // الشاشة السفلية لإضافة جهة الشحن (BottomSheet)
  void _showAddCourierSheet() {
    final bool isArabic = context.isArabicRead;
    TextEditingController nameCtrl = TextEditingController();
    TextEditingController phoneCtrl = TextEditingController();
    TextEditingController feeCtrl = TextEditingController();

    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (sheetCtx) => Directionality(
        textDirection: isArabic ? TextDirection.rtl : TextDirection.ltr,
        child: Container(
          padding: EdgeInsets.only(
            top: 20,
            left: 20,
            right: 20,
            bottom: MediaQuery.of(sheetCtx).viewInsets.bottom + 20,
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
                    margin: const EdgeInsets.only(bottom: 20),
                    decoration: BoxDecoration(
                      color: Colors.grey.shade300,
                      borderRadius: BorderRadius.circular(10),
                    ),
                  ),
                ),

                Row(
                  children: [
                    Icon(Icons.local_shipping_rounded, color: primaryNavy, size: 28),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Text(
                        isArabic ? 'إضافة جهة شحن جديدة' : 'Add New Shipping Courier',
                        style: TextStyle(
                          fontFamily: 'Cairo',
                          fontWeight: FontWeight.bold,
                          color: primaryNavy,
                          fontSize: 18,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 24),

                TextField(
                  controller: nameCtrl,
                  style: const TextStyle(fontFamily: 'Cairo'),
                  decoration: InputDecoration(
                    labelText: isArabic ? 'اسم الشركة / المندوب' : 'Company / Courier Name',
                    labelStyle: const TextStyle(fontFamily: 'Cairo'),
                    filled: true,
                    fillColor: Colors.grey.shade50,
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(12),
                      borderSide: BorderSide.none,
                    ),
                    prefixIcon: Icon(Icons.business, color: primaryNavy),
                  ),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: phoneCtrl,
                  keyboardType: TextInputType.phone,
                  style: const TextStyle(fontFamily: 'Cairo'),
                  decoration: InputDecoration(
                    labelText: isArabic ? 'رقم الهاتف للتواصل' : 'Contact Phone Number',
                    labelStyle: const TextStyle(fontFamily: 'Cairo'),
                    filled: true,
                    fillColor: Colors.grey.shade50,
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(12),
                      borderSide: BorderSide.none,
                    ),
                    prefixIcon: Icon(Icons.phone, color: primaryNavy),
                  ),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: feeCtrl,
                  keyboardType: TextInputType.number,
                  style: const TextStyle(fontFamily: 'Cairo'),
                  decoration: InputDecoration(
                    labelText: isArabic
                        ? 'تكلفة الشحن الافتراضية (ج.م)'
                        : 'Default Shipping Fee (EGP)',
                    labelStyle: const TextStyle(fontFamily: 'Cairo'),
                    filled: true,
                    fillColor: Colors.grey.shade50,
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(12),
                      borderSide: BorderSide.none,
                    ),
                    prefixIcon: const Icon(Icons.attach_money, color: Colors.green),
                  ),
                ),

                const SizedBox(height: 24),

                Row(
                  children: [
                    Expanded(
                      child: TextButton(
                        onPressed: () => Navigator.pop(sheetCtx),
                        style: TextButton.styleFrom(
                          padding: const EdgeInsets.symmetric(vertical: 14),
                        ),
                        child: Text(
                          isArabic ? 'إلغاء' : 'Cancel',
                          style: const TextStyle(
                            fontFamily: 'Cairo',
                            color: Colors.grey,
                            fontWeight: FontWeight.bold,
                            fontSize: 16,
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      flex: 2,
                      child: ElevatedButton(
                        style: ElevatedButton.styleFrom(
                          backgroundColor: brandOrange,
                          padding: const EdgeInsets.symmetric(vertical: 14),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(12),
                          ),
                        ),
                        onPressed: () async {
                          String name = nameCtrl.text.trim();
                          String phone = phoneCtrl.text.trim();
                          double defaultFee = double.tryParse(feeCtrl.text) ?? 0.0;
                          String currentUserId = _auth.currentUser?.uid ?? '';

                          if (name.isEmpty) {
                            ScaffoldMessenger.of(context).showSnackBar(
                              SnackBar(
                                content: Text(
                                  isArabic
                                      ? 'برجاء إدخال اسم الشركة أو المندوب أولاً'
                                      : 'Please enter the company or courier name first',
                                  style: const TextStyle(fontFamily: 'Cairo'),
                                ),
                                backgroundColor: Colors.red,
                              ),
                            );
                            return;
                          }

                          showDialog(
                            context: context,
                            barrierDismissible: false,
                            builder: (loadingCtx) =>
                                Center(child: CircularProgressIndicator(color: brandOrange)),
                          );

                          try {
                            await _firestore.collection('couriers').add({
                              'name': name,
                              'phone': phone,
                              'defaultFee': defaultFee,
                              'isActive': true,
                              'userId': currentUserId,
                              'createdAt': FieldValue.serverTimestamp(),
                            });

                            if (!mounted) return;

                            Navigator.of(context, rootNavigator: true).pop();
                            if (sheetCtx.mounted) {
                              Navigator.pop(sheetCtx);
                            }

                            _showSuccessDialog();
                          } catch (e) {
                            if (!mounted) return;
                            Navigator.of(context, rootNavigator: true).pop();
                            ScaffoldMessenger.of(context).showSnackBar(
                              SnackBar(
                                content: Text(
                                  isArabic
                                      ? 'حدث خطأ أثناء الحفظ: $e'
                                      : 'Error while saving: $e',
                                  style: const TextStyle(fontFamily: 'Cairo'),
                                ),
                                backgroundColor: Colors.red,
                              ),
                            );
                          }
                        },
                        child: Text(
                          isArabic ? 'حفظ البيانات' : 'Save Details',
                          style: const TextStyle(
                            fontFamily: 'Cairo',
                            fontWeight: FontWeight.bold,
                            color: Colors.white,
                            fontSize: 16,
                          ),
                        ),
                      ),
                    )
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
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
            icon: const Icon(Icons.arrow_back_ios_new_rounded, color: Colors.white, size: 20),
            onPressed: () => _handleBackNavigation(context),
          )
              : null,
          title: Text(
            context.tr('شركات الشحن والمندوبين', 'Shipping & Couriers'),
            style: const TextStyle(
              fontFamily: 'Cairo',
              fontWeight: FontWeight.bold,
              color: Colors.white,
              fontSize: 18,
            ),
          ),
          centerTitle: true,
          backgroundColor: primaryNavy,
          elevation: 0,
          actions: isArabic
              ? [
            IconButton(
              icon: const Icon(Icons.arrow_forward_ios_rounded, color: Colors.white, size: 20),
              onPressed: () => _handleBackNavigation(context),
            ),
            const SizedBox(width: 8),
          ]
              : null,
        ),
        floatingActionButton: FloatingActionButton.extended(
          backgroundColor: brandOrange,
          onPressed: _showAddCourierSheet,
          icon: const Icon(Icons.add, color: Colors.white),
          label: Text(
            context.tr('إضافة مندوب', 'Add Courier'),
            style: const TextStyle(
              fontFamily: 'Cairo',
              fontWeight: FontWeight.bold,
              color: Colors.white,
            ),
          ),
        ),
        body: Column(
          children: [
            Container(
              color: primaryNavy,
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
              child: TextField(
                onChanged: (val) => setState(() => _searchQuery = val.toLowerCase()),
                style: const TextStyle(fontFamily: 'Cairo', fontSize: 14),
                decoration: InputDecoration(
                  hintText: context.tr(
                    'ابحث عن اسم الشركة أو المندوب...',
                    'Search company or courier name...',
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
              child: StreamBuilder<QuerySnapshot>(
                stream: _firestore.collection('couriers').orderBy('createdAt', descending: true).snapshots(),
                builder: (context, snapshot) {
                  if (snapshot.connectionState == ConnectionState.waiting) {
                    return Center(child: CircularProgressIndicator(color: brandOrange));
                  }
                  if (snapshot.hasError) {
                    return Center(
                      child: Text(
                        context.tr(
                          'غير مسموح بقراءة البيانات، تأكد من الـ Rules',
                          'Permission denied. Please check Firestore Rules',
                        ),
                        textAlign: TextAlign.center,
                        style: const TextStyle(fontFamily: 'Cairo', color: Colors.red),
                      ),
                    );
                  }
                  if (!snapshot.hasData || snapshot.data!.docs.isEmpty) {
                    return Center(
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          Icon(Icons.directions_car_filled_rounded, size: 60, color: Colors.grey.shade300),
                          const SizedBox(height: 12),
                          Text(
                            context.tr(
                              'لا توجد جهات شحن مسجلة بعد',
                              'No shipping couriers registered yet',
                            ),
                            style: const TextStyle(fontFamily: 'Cairo', color: Colors.grey, fontSize: 16),
                          ),
                        ],
                      ),
                    );
                  }

                  var docs = snapshot.data!.docs;
                  if (_searchQuery.isNotEmpty) {
                    docs = docs.where((doc) {
                      final data = doc.data() as Map<String, dynamic>;
                      return (data['name'] ?? '').toString().toLowerCase().contains(_searchQuery);
                    }).toList();
                  }

                  return ListView.builder(
                    padding: const EdgeInsets.all(16),
                    itemCount: docs.length,
                    itemBuilder: (context, index) {
                      final data = docs[index].data() as Map<String, dynamic>;
                      String docId = docs[index].id;
                      String rawName = (data['name'] ?? '').toString().trim();
                      String name = rawName.isEmpty ? context.tr('غير معروف', 'Unknown') : rawName;
                      String rawPhone = (data['phone'] ?? '').toString().trim();
                      String phone = rawPhone.isEmpty ? context.tr('لا يوجد رقم', 'No phone number') : rawPhone;
                      double fee = double.tryParse((data['defaultFee'] ?? 0).toString()) ?? 0.0;
                      bool isActive = data['isActive'] ?? true;

                      return Card(
                        elevation: 0,
                        margin: const EdgeInsets.only(bottom: 12),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(12),
                          side: BorderSide(color: Colors.grey.shade300),
                        ),
                        child: ListTile(
                          contentPadding: const EdgeInsets.all(12),
                          leading: CircleAvatar(
                            backgroundColor: isActive ? Colors.blue.shade50 : Colors.grey.shade200,
                            radius: 25,
                            child: Icon(
                              Icons.local_shipping_rounded,
                              color: isActive ? Colors.blue.shade700 : Colors.grey,
                            ),
                          ),
                          title: Text(
                            name,
                            style: TextStyle(
                              fontFamily: 'Cairo',
                              fontWeight: FontWeight.bold,
                              fontSize: 15,
                              decoration: isActive ? null : TextDecoration.lineThrough,
                            ),
                          ),
                          subtitle: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              const SizedBox(height: 4),
                              Row(
                                children: [
                                  const Icon(Icons.phone, size: 14, color: Colors.grey),
                                  const SizedBox(width: 4),
                                  Text(
                                    phone,
                                    style: const TextStyle(
                                      fontFamily: 'Cairo',
                                      fontSize: 12,
                                      color: Colors.grey,
                                    ),
                                  ),
                                ],
                              ),
                              const SizedBox(height: 4),
                              Row(
                                children: [
                                  const Icon(Icons.attach_money, size: 14, color: Colors.green),
                                  const SizedBox(width: 4),
                                  Text(
                                    isArabic
                                        ? 'تسعيرة الشحن: ${context.fmtNum(fee)} $currency'
                                        : 'Shipping Fee: $fee $currency',
                                    style: const TextStyle(
                                      fontFamily: 'Cairo',
                                      fontSize: 12,
                                      color: Colors.green,
                                      fontWeight: FontWeight.bold,
                                    ),
                                  ),
                                ],
                              ),
                            ],
                          ),
                          trailing: Switch(
                            value: isActive,
                            activeThumbColor: brandOrange,
                            onChanged: (val) {
                              _firestore.collection('couriers').doc(docId).update({'isActive': val});
                            },
                          ),
                        ),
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
  }
}