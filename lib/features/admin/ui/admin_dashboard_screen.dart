import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:go_router/go_router.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:image_picker/image_picker.dart';
import 'package:firebase_storage/firebase_storage.dart';
import '../../../core/routing/routes.dart';
import '../../../core/di/dependency_injection.dart';
import '../../../core/localization/locale_cubit.dart';

// استدعاءات الشاشات والـ Cubits المطلوبة
import 'storekeeper_audit_screen.dart';
import 'manage_products_screen.dart';
import 'manage_categories_screen.dart';
import 'admin_orders_screen.dart';
import 'admin_coupons_screen.dart';
import 'admin_banner_screen.dart';
import 'manual_purchase_screen.dart';
import 'purchases_history_screen.dart';
import 'sales_invoices_screen.dart';
import 'pos_screen.dart';
import 'inventory_audit_screen.dart';
import 'treasury_screen.dart';
import 'shipping_companies_screen.dart';
import 'waybills_screen.dart';
import '../../purchases/ui/ai_purchase_screen.dart';
import '../../partners/ui/supplier_screen.dart';
import '../../partners/ui/customers_screen.dart';
import '../../partners/ui/partners_management_screen.dart';
import '../../admin/logic/admin_orders_cubit.dart';
import 'manage_returns_screen.dart';
import 'widgets/naaseh_control_sheet.dart';
import 'app_update_admin_screen.dart';
import 'package:ecommerce_core_app/features/on_demand/ui/on_demand_hub_screen.dart';
import 'package:ecommerce_core_app/features/on_demand/ui/on_demand_staging_inbox_screen.dart';
import 'package:ecommerce_core_app/features/on_demand/ui/on_demand_orders_screen.dart';
import 'package:ecommerce_core_app/features/on_demand/ui/on_demand_settings_screen.dart';
import 'package:ecommerce_core_app/features/on_demand/logic/on_demand_cubit.dart';

class _HubActionItem {
  final String title;
  final String subtitle;
  final IconData icon;
  final Color color;
  final VoidCallback onTap;

  const _HubActionItem({
    required this.title,
    required this.subtitle,
    required this.icon,
    required this.color,
    required this.onTap,
  });
}

class AdminDashboardScreen extends StatefulWidget {
  const AdminDashboardScreen({super.key});

  @override
  State<AdminDashboardScreen> createState() => _AdminDashboardScreenState();
}

class _AdminDashboardScreenState extends State<AdminDashboardScreen> {
  final User? currentUser = FirebaseAuth.instance.currentUser;
  String? profileImageUrl;

  @override
  void initState() {
    super.initState();
    _loadUserProfile();
  }

  void _showCenterSnackBar(String message, {bool isError = false}) {
    if (!mounted) return;
    final bool isArabic = context.isArabicRead;
    const Color primaryNavy = Color(0xFF0D1B2A);
    const Color accentGold = Color(0xFFFFD166);
    final Color statusColor = isError ? Colors.redAccent : accentGold;

    bool isDialogOpen = true;
    BuildContext? dialogContext;

    showGeneralDialog(
      context: context,
      useRootNavigator: true,
      barrierDismissible: true,
      barrierLabel: 'Dismiss',
      barrierColor: Colors.black.withAlpha(95),
      transitionDuration: const Duration(milliseconds: 220),
      pageBuilder: (ctx, anim1, anim2) {
        dialogContext = ctx;
        return Directionality(
          textDirection: isArabic ? TextDirection.rtl : TextDirection.ltr,
          child: Center(
            child: Material(
              color: Colors.transparent,
              child: Container(
                constraints: const BoxConstraints(maxWidth: 280),
                margin: const EdgeInsets.symmetric(horizontal: 32),
                padding:
                const EdgeInsets.symmetric(horizontal: 24, vertical: 20),
                decoration: BoxDecoration(
                  color: primaryNavy,
                  borderRadius: BorderRadius.circular(22),
                  border: Border.all(color: statusColor, width: 1.6),
                  boxShadow: [
                    BoxShadow(
                      color: Colors.black.withAlpha(120),
                      blurRadius: 20,
                      offset: const Offset(0, 8),
                    ),
                  ],
                ),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Container(
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                        color: statusColor.withAlpha(28),
                        shape: BoxShape.circle,
                      ),
                      child: Icon(
                        isError
                            ? Icons.error_outline_rounded
                            : Icons.check_circle_rounded,
                        color: statusColor,
                        size: 36,
                      ),
                    ),
                    const SizedBox(height: 12),
                    Text(
                      message,
                      textAlign: TextAlign.center,
                      style: const TextStyle(
                        fontFamily: 'Cairo',
                        fontSize: 15,
                        fontWeight: FontWeight.bold,
                        color: Colors.white,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        );
      },
      transitionBuilder: (ctx, anim1, anim2, child) {
        return FadeTransition(
          opacity: anim1,
          child: ScaleTransition(
            scale: Tween<double>(begin: 0.85, end: 1.0).animate(
              CurvedAnimation(parent: anim1, curve: Curves.easeOutBack),
            ),
            child: child,
          ),
        );
      },
    ).then((_) => isDialogOpen = false);

    Future.delayed(const Duration(milliseconds: 1600), () {
      if (isDialogOpen &&
          dialogContext != null &&
          dialogContext!.mounted &&
          Navigator.of(dialogContext!).canPop()) {
        Navigator.of(dialogContext!).pop();
      }
    });
  }

  Future<void> _loadUserProfile() async {
    if (currentUser == null) return;
    try {
      var doc = await FirebaseFirestore.instance
          .collection('users')
          .doc(currentUser!.uid)
          .get();
      if (doc.exists && doc.data() != null) {
        if (!mounted) return;
        setState(() {
          profileImageUrl = doc.data()?['profileImage'];
        });
      }
    } catch (e) {
      debugPrint("Error loading profile: $e");
    }
  }

  Future<void> _resetTestData(BuildContext context) async {
    final bool isArabic = context.isArabicRead;
    showDialog(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => const Center(
        child: CircularProgressIndicator(color: Colors.deepPurpleAccent),
      ),
    );

    try {
      final firestore = FirebaseFirestore.instance;

      final ordersSnap = await firestore.collection('orders').get();
      final returnsSnap = await firestore.collection('return_requests').get();
      final ledgersSnap = await firestore.collection('ledger_entries').get();

      List<Future> deleteFutures = [];
      for (var doc in ordersSnap.docs) {
        deleteFutures.add(doc.reference.delete());
      }
      for (var doc in returnsSnap.docs) {
        deleteFutures.add(doc.reference.delete());
      }
      for (var doc in ledgersSnap.docs) {
        deleteFutures.add(doc.reference.delete());
      }
      await Future.wait(deleteFutures);

      final productsSnap = await firestore.collection('products').get();
      Map<String, String> productNameToId = {};
      for (var prodDoc in productsSnap.docs) {
        final prodData = prodDoc.data();
        String name = (prodData['name'] ?? '').toString().trim().toLowerCase();
        if (name.isNotEmpty) {
          productNameToId[name] = prodDoc.id;
        }
      }

      final purchasesSnap = await firestore.collection('purchases').get();
      Map productTotalQty = {};
      Map productBatches = {};

      for (var invoice in purchasesSnap.docs) {
        final data = invoice.data();
        final List items = (data['items'] ?? []) as List;
        String supplierName = data['supplierName'] ?? 'مورد غير محدد';
        var invoiceDate = data['date'] ?? data['invoiceDate'] ?? Timestamp.now();

        for (var item in items) {
          final itemMap = item as Map;
          final String productName =
          (itemMap['productName'] ?? '').toString().trim();
          final int qty = (itemMap['quantity'] ?? 0).toInt();
          final double costPrice = (itemMap['costPerPiece'] ??
              itemMap['unitPrice'] ??
              itemMap['costPrice'] ??
              0.0)
              .toDouble();

          if (productName.isEmpty || qty <= 0) continue;

          String lowerName = productName.toLowerCase();
          productTotalQty[lowerName] = (productTotalQty[lowerName] ?? 0) + qty;

          if (productBatches[lowerName] == null) {
            productBatches[lowerName] = [];
          }

          (productBatches[lowerName] as List).add({
            'batchId':
            'reset_inv_${invoice.id}_${DateTime.now().millisecondsSinceEpoch}',
            'quantity': qty,
            'costPrice': costPrice,
            'supplierName': supplierName,
            'dateAdded': invoiceDate,
          });
        }
      }

      List<Future> updateProductsFutures = [];

      for (var prodDoc in productsSnap.docs) {
        String prodId = prodDoc.id;
        String prodName =
        (prodDoc.data()['name'] ?? '').toString().trim().toLowerCase();

        if (productTotalQty.containsKey(prodName)) {
          int exactQty = (productTotalQty[prodName] ?? 0).toInt();
          updateProductsFutures.add(
            firestore.collection('products').doc(prodId).update({
              'stockQuantity': exactQty,
              'batches': productBatches[prodName],
              'inStock': exactQty > 0,
            }),
          );
        } else {
          updateProductsFutures.add(
            firestore.collection('products').doc(prodId).update({
              'stockQuantity': 0,
              'batches': [],
              'inStock': false,
            }),
          );
        }
      }

      await Future.wait(updateProductsFutures);

      if (!context.mounted) return;
      Navigator.of(context, rootNavigator: true).pop();

      showDialog(
        context: context,
        builder: (successContext) => Directionality(
          textDirection: isArabic ? TextDirection.rtl : TextDirection.ltr,
          child: Dialog(
            shape:
            RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
            elevation: 10,
            child: Padding(
              padding: const EdgeInsets.all(24.0),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Container(
                    padding: const EdgeInsets.all(16),
                    decoration: BoxDecoration(
                      color: Colors.deepPurple.withAlpha(25),
                      shape: BoxShape.circle,
                    ),
                    child: const Icon(
                      Icons.settings_backup_restore_rounded,
                      color: Colors.deepPurpleAccent,
                      size: 48,
                    ),
                  ),
                  const SizedBox(height: 16),
                  Text(
                    isArabic ? 'تمت إعادة التهيئة بنجاح' : 'Reset Completed',
                    style: const TextStyle(
                      fontWeight: FontWeight.bold,
                      fontFamily: 'Cairo',
                      fontSize: 20,
                      color: Color(0xFF0D1B2A),
                    ),
                  ),
                  const SizedBox(height: 8),
                  Text(
                    isArabic
                        ? 'تم مسح العمليات، ومطابقة أسماء المنتجات مع فواتير المشتريات، واستعادة المخزون بنجاح.'
                        : 'Transactions were cleared, products matched with purchase invoices, and stock restored.',
                    textAlign: TextAlign.center,
                    style: const TextStyle(
                      fontFamily: 'Cairo',
                      fontSize: 14,
                      color: Colors.black87,
                      height: 1.5,
                    ),
                  ),
                  const SizedBox(height: 24),
                  SizedBox(
                    width: double.infinity,
                    child: ElevatedButton(
                      onPressed: () => Navigator.pop(successContext),
                      style: ElevatedButton.styleFrom(
                        backgroundColor: const Color(0xFF0D1B2A),
                        elevation: 0,
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(12),
                        ),
                        padding: const EdgeInsets.symmetric(vertical: 12),
                      ),
                      child: Text(
                        isArabic ? 'حسناً' : 'OK',
                        style: const TextStyle(
                          color: Colors.white,
                          fontWeight: FontWeight.bold,
                          fontFamily: 'Cairo',
                          fontSize: 16,
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      );
    } catch (e) {
      if (!context.mounted) return;
      Navigator.of(context, rootNavigator: true).pop();
      _showCenterSnackBar(
        isArabic ? 'خطأ أثناء التهيئة: $e' : 'Reset error: $e',
        isError: true,
      );
    }
  }

  Future<void> _updateProfileImage() async {
    final user = FirebaseAuth.instance.currentUser;
    if (user == null) return;

    final picker = ImagePicker();
    final pickedFile = await picker.pickImage(
      source: ImageSource.gallery,
      maxWidth: 800,
      imageQuality: 75,
    );
    if (pickedFile == null || !mounted) return;

    showDialog(
      context: context,
      barrierDismissible: false,
      builder: (_) => const Center(
        child: CircularProgressIndicator(color: Color(0xFFFFD166)),
      ),
    );

    try {
      final String fileName = 'user_profiles/${user.uid}.jpg';
      final TaskSnapshot snap = await FirebaseStorage.instance
          .ref(fileName)
          .putFile(File(pickedFile.path));
      final String downloadUrl = await snap.ref.getDownloadURL();

      await FirebaseFirestore.instance.collection('users').doc(user.uid).set({
        'profileImage': downloadUrl,
        'updatedAt': FieldValue.serverTimestamp(),
      }, SetOptions(merge: true));

      if (!mounted) return;
      setState(() => profileImageUrl = downloadUrl);

      Navigator.of(context, rootNavigator: true).pop();
      _showCenterSnackBar(
        context.trRead(
          'تم تحديث صورة البروفايل بنجاح',
          'Profile image updated successfully',
        ),
      );
    } catch (e) {
      if (!mounted) return;
      Navigator.of(context, rootNavigator: true).pop();
      _showCenterSnackBar(
        context.trRead(
          'تعذر رفع الصورة، حاول مرة أخرى',
          'Failed to upload image, please try again',
        ),
        isError: true,
      );
      debugPrint('Upload Profile Image Error: $e');
    }
  }

  void _showSystemSettingsSheet() async {
    final bool isArabic = context.isArabicRead;
    showModalBottomSheet(
      context: context,
      backgroundColor: Colors.transparent,
      builder: (ctx) => Directionality(
        textDirection: isArabic ? TextDirection.rtl : TextDirection.ltr,
        child: Container(
          padding: const EdgeInsets.all(20),
          decoration: const BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Row(
                    children: [
                      const Icon(
                        Icons.settings_system_daydream_rounded,
                        color: Color(0xFF0D1B2A),
                      ),
                      const SizedBox(width: 8),
                      Text(
                        isArabic
                            ? 'إعدادات ومعلومات النظام'
                            : 'System Settings & Info',
                        style: const TextStyle(
                          fontFamily: 'Cairo',
                          fontWeight: FontWeight.bold,
                          fontSize: 16,
                        ),
                      ),
                    ],
                  ),
                  InkWell(
                    onTap: () {
                      if (Navigator.canPop(ctx)) Navigator.pop(ctx);
                    },
                    borderRadius: BorderRadius.circular(8),
                    child: Container(
                      height: 32,
                      width: 32,
                      decoration: BoxDecoration(
                        color: Colors.white,
                        borderRadius: BorderRadius.circular(8),
                        border: Border.all(color: Colors.black, width: 2),
                      ),
                      child: const Icon(
                        Icons.close,
                        color: Colors.black,
                        size: 20,
                      ),
                    ),
                  ),
                ],
              ),
              const Divider(height: 24),
              ListTile(
                leading: const Icon(Icons.cloud_done, color: Colors.green),
                title: Text(
                  isArabic
                      ? 'خوادم قاعدة البيانات (Firebase)'
                      : 'Database Servers (Firebase)',
                  style: const TextStyle(
                    fontFamily: 'Cairo',
                    fontWeight: FontWeight.bold,
                    fontSize: 13,
                  ),
                ),
                subtitle: Text(
                  isArabic
                      ? 'متصل وتعمل بكفاءة عالية'
                      : 'Connected and running smoothly',
                  style: const TextStyle(
                    fontFamily: 'Cairo',
                    fontSize: 11,
                    color: Colors.green,
                  ),
                ),
              ),
              ListTile(
                leading: const Icon(Icons.update, color: Colors.blue),
                title: Text(
                  isArabic ? 'إصدار النظام الحالي' : 'Current System Version',
                  style: const TextStyle(
                    fontFamily: 'Cairo',
                    fontWeight: FontWeight.bold,
                    fontSize: 13,
                  ),
                ),
                subtitle: const Text(
                  'ERP Core v3.0.0 — Unified Hub',
                  style: TextStyle(
                    fontFamily: 'Cairo',
                    fontSize: 11,
                    color: Colors.grey,
                  ),
                ),
              ),
              const SizedBox(height: 20),
            ],
          ),
        ),
      ),
    );
  }

  void _showReconciliationDialog(BuildContext context) {
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (ctx) => const ReconciliationBottomSheet(),
    );
  }

  void _showStaffManagementSheet(BuildContext context) {
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (ctx) => const StaffManagementBottomSheet(),
    );
  }

  void _showPaymentGatewaysSettingsSheet(BuildContext context) {
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (ctx) => const PaymentGatewaysBottomSheet(),
    );
  }

  void _showTickerControlSheet(BuildContext context) {
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (ctx) => const TickerControlBottomSheet(),
    );
  }

  void _showCashbackControlSheet(BuildContext context) {
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (ctx) => const CashbackControlBottomSheet(),
    );
  }

  void _showNaasehControlSheet(BuildContext context) {
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (ctx) => const NaasehControlBottomSheet(),
    );
  }

  void _showLowStockSheet(BuildContext context, List lowStockItems) {
    final bool isArabic = context.isArabicRead;
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (sheetContext) => Directionality(
        textDirection: isArabic ? TextDirection.rtl : TextDirection.ltr,
        child: Container(
          padding: const EdgeInsets.all(20),
          decoration: const BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Center(
                child: Container(
                  width: 40,
                  height: 5,
                  margin: const EdgeInsets.only(bottom: 20),
                  decoration: BoxDecoration(
                    color: Colors.grey.shade300,
                    borderRadius: BorderRadius.circular(3),
                  ),
                ),
              ),
              Row(
                children: [
                  const Icon(
                    Icons.warning_rounded,
                    color: Colors.red,
                    size: 28,
                  ),
                  const SizedBox(width: 8),
                  Text(
                    isArabic ? 'تنبيه نواقص المخزون' : 'Low Stock Alerts',
                    style: const TextStyle(
                      fontSize: 18,
                      fontWeight: FontWeight.bold,
                      fontFamily: 'Cairo',
                    ),
                  ),
                  const Spacer(),
                  Container(
                    padding:
                    const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                    decoration: BoxDecoration(
                      color: Colors.red.shade50,
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: Text(
                      isArabic
                          ? '${AppLanguageHelper.formatNumbers(lowStockItems.length.toString(), true)} منتج'
                          : '${lowStockItems.length} items',
                      style: const TextStyle(
                        color: Colors.red,
                        fontWeight: FontWeight.bold,
                        fontFamily: 'Cairo',
                      ),
                    ),
                  ),
                  const SizedBox(width: 12),
                  InkWell(
                    onTap: () {
                      if (Navigator.canPop(sheetContext)) {
                        Navigator.pop(sheetContext);
                      }
                    },
                    borderRadius: BorderRadius.circular(8),
                    child: Container(
                      height: 32,
                      width: 32,
                      decoration: BoxDecoration(
                        color: Colors.white,
                        borderRadius: BorderRadius.circular(8),
                        border: Border.all(color: Colors.black, width: 2),
                      ),
                      child: const Icon(
                        Icons.close,
                        color: Colors.black,
                        size: 20,
                      ),
                    ),
                  ),
                ],
              ),
              const Divider(height: 30),
              Flexible(
                child: ListView.separated(
                  shrinkWrap: true,
                  itemCount: lowStockItems.length,
                  separatorBuilder: (ctx, index) => const Divider(),
                  itemBuilder: (ctx, index) {
                    final item = lowStockItems[index] as Map;
                    final name = item['name'] ??
                        (isArabic ? 'منتج غير معروف' : 'Unknown Product');
                    final stock = item['stockQuantity'] ?? 0;
                    return ListTile(
                      contentPadding: EdgeInsets.zero,
                      leading: CircleAvatar(
                        backgroundColor: Colors.red.shade50,
                        child: const Icon(
                          Icons.inventory_2_outlined,
                          color: Colors.red,
                          size: 20,
                        ),
                      ),
                      title: Text(
                        name.toString(),
                        style: const TextStyle(
                          fontWeight: FontWeight.bold,
                          fontFamily: 'Cairo',
                          fontSize: 14,
                        ),
                      ),
                      trailing: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 12,
                          vertical: 8,
                        ),
                        decoration: BoxDecoration(
                          color: Colors.red,
                          borderRadius: BorderRadius.circular(8),
                        ),
                        child: Text(
                          isArabic
                              ? 'باقي: ${AppLanguageHelper.formatNumbers(stock.toString(), true)}'
                              : 'Left: $stock',
                          style: const TextStyle(
                            color: Colors.white,
                            fontWeight: FontWeight.bold,
                            fontSize: 13,
                            fontFamily: 'Cairo',
                          ),
                        ),
                      ),
                    );
                  },
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  /// نافذة موحدة منظمة تعرض الشاشات المترابطة داخل كل كارت ذكي (بدون Dropdowns)
  void _openUnifiedHubModal({
    required String title,
    required IconData headerIcon,
    required Color accentColor,
    required List<_HubActionItem> items,
  }) {
    final bool isArabic = context.isArabicRead;
    HapticFeedback.selectionClick();

    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (sheetCtx) => Directionality(
        textDirection: isArabic ? TextDirection.rtl : TextDirection.ltr,
        child: Container(
          constraints: BoxConstraints(
            maxHeight: MediaQuery.of(sheetCtx).size.height * 0.82,
          ),
          padding: const EdgeInsets.fromLTRB(18, 14, 18, 22),
          decoration: const BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Center(
                child: Container(
                  width: 42,
                  height: 5,
                  decoration: BoxDecoration(
                    color: Colors.grey.shade300,
                    borderRadius: BorderRadius.circular(10),
                  ),
                ),
              ),
              const SizedBox(height: 14),
              Row(
                children: [
                  Container(
                    padding: const EdgeInsets.all(9),
                    decoration: BoxDecoration(
                      color: accentColor.withAlpha(28),
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: Icon(headerIcon, color: accentColor, size: 22),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      title,
                      style: const TextStyle(
                        fontFamily: 'Cairo',
                        fontSize: 16.5,
                        fontWeight: FontWeight.bold,
                        color: Color(0xFF0D1B2A),
                      ),
                    ),
                  ),
                  InkWell(
                    onTap: () => Navigator.pop(sheetCtx),
                    borderRadius: BorderRadius.circular(8),
                    child: Container(
                      height: 32,
                      width: 32,
                      decoration: BoxDecoration(
                        color: Colors.white,
                        borderRadius: BorderRadius.circular(8),
                        border: Border.all(color: Colors.black, width: 2),
                      ),
                      child: const Icon(
                        Icons.close,
                        color: Colors.black,
                        size: 20,
                      ),
                    ),
                  ),
                ],
              ),
              const Divider(height: 22),
              Flexible(
                child: ListView.separated(
                  shrinkWrap: true,
                  itemCount: items.length,
                  separatorBuilder: (_, __) => const SizedBox(height: 10),
                  itemBuilder: (_, idx) {
                    final item = items[idx];
                    return InkWell(
                      onTap: () {
                        HapticFeedback.selectionClick();
                        Navigator.pop(sheetCtx);
                        WidgetsBinding.instance.addPostFrameCallback((_) {
                          if (mounted) item.onTap();
                        });
                      },
                      borderRadius: BorderRadius.circular(14),
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 14,
                          vertical: 12,
                        ),
                        decoration: BoxDecoration(
                          color: const Color(0xFFF8FAFC),
                          borderRadius: BorderRadius.circular(14),
                          border: Border.all(
                            color: item.color.withAlpha(110),
                            width: 1.2,
                          ),
                        ),
                        child: Row(
                          children: [
                            CircleAvatar(
                              radius: 21,
                              backgroundColor: item.color.withAlpha(28),
                              child: Icon(
                                item.icon,
                                color: item.color,
                                size: 22,
                              ),
                            ),
                            const SizedBox(width: 12),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    item.title,
                                    style: const TextStyle(
                                      fontFamily: 'Cairo',
                                      fontSize: 14,
                                      fontWeight: FontWeight.bold,
                                      color: Color(0xFF0D1B2A),
                                    ),
                                  ),
                                  const SizedBox(height: 2),
                                  Text(
                                    item.subtitle,
                                    style: TextStyle(
                                      fontFamily: 'Cairo',
                                      fontSize: 11.5,
                                      color: Colors.grey.shade600,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            Icon(
                              isArabic
                                  ? Icons.chevron_left_rounded
                                  : Icons.chevron_right_rounded,
                              textDirection: TextDirection.ltr,
                              color: item.color,
                              size: 22,
                            ),
                          ],
                        ),
                      ),
                    );
                  },
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildUnifiedHubCard({
    required String title,
    required String subtitle,
    required IconData icon,
    required Color color,
    required int toolsCount,
    required VoidCallback onTap,
  }) {
    final bool isArabic = context.isArabic;
    return Card(
      elevation: 0,
      color: Colors.white,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(18),
        side: BorderSide(color: color.withAlpha(165), width: 1.5),
      ),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(18),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 12),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  CircleAvatar(
                    radius: 20,
                    backgroundColor: color.withAlpha(28),
                    child: Icon(icon, size: 22, color: color),
                  ),
                  Container(
                    padding:
                    const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                    decoration: BoxDecoration(
                      color: color.withAlpha(24),
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: Text(
                      isArabic
                          ? '${context.fmtNum(toolsCount)} شاشات'
                          : '$toolsCount tools',
                      style: TextStyle(
                        fontFamily: 'Cairo',
                        fontSize: 10.5,
                        fontWeight: FontWeight.bold,
                        color: color,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              Align(
                alignment:
                isArabic ? Alignment.centerRight : Alignment.centerLeft,
                child: Text(
                  title,
                  style: const TextStyle(
                    fontSize: 13.5,
                    fontWeight: FontWeight.bold,
                    fontFamily: 'Cairo',
                    color: Color(0xFF0D1B2A),
                    height: 1.25,
                  ),
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              const SizedBox(height: 4),
              Align(
                alignment:
                isArabic ? Alignment.centerRight : Alignment.centerLeft,
                child: Text(
                  subtitle,
                  style: TextStyle(
                    fontSize: 10.5,
                    fontFamily: 'Cairo',
                    color: Colors.grey.shade600,
                    height: 1.3,
                  ),
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildPipelineStep({
    required String title,
    required IconData icon,
    required Color color,
    required String count,
  }) {
    return Container(
      padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 2),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: color.withAlpha(153), width: 1.5),
        boxShadow: [
          BoxShadow(
            color: color.withAlpha(10),
            blurRadius: 4,
            offset: const Offset(0, 2),
          ),
        ],
      ),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Icon(icon, color: color, size: 20),
          const SizedBox(height: 6),
          Text(
            count,
            style: TextStyle(
              color: color,
              fontSize: 14,
              fontWeight: FontWeight.bold,
              fontFamily: 'Cairo',
              height: 1.0,
            ),
          ),
          const SizedBox(height: 4),
          FittedBox(
            fit: BoxFit.scaleDown,
            child: Text(
              title,
              style: const TextStyle(
                fontFamily: 'Cairo',
                fontSize: 11,
                fontWeight: FontWeight.bold,
                color: Colors.black87,
              ),
              textAlign: TextAlign.center,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildSectionTitle(String title, IconData icon) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Row(
        children: [
          Icon(icon, size: 22, color: const Color(0xFF0D1B2A)),
          const SizedBox(width: 8),
          Text(
            title,
            style: const TextStyle(
              fontFamily: 'Cairo',
              fontWeight: FontWeight.bold,
              fontSize: 16,
              color: Color(0xFF0D1B2A),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildReturnsCard(int count, double total, BuildContext context) {
    final bool isArabic = context.isArabic;
    bool hasReturns = count > 0;
    return Card(
      elevation: 0,
      margin: EdgeInsets.zero,
      color: hasReturns ? Colors.orange.shade50 : Colors.white,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: BorderSide(
          color: hasReturns ? Colors.orange.shade400 : Colors.grey.shade300,
          width: 1.5,
        ),
      ),
      child: InkWell(
        onTap: () {
          HapticFeedback.selectionClick();
          Navigator.push(
            context,
            MaterialPageRoute(builder: (_) => const ManageReturnsScreen()),
          );
        },
        borderRadius: BorderRadius.circular(16),
        child: Padding(
          padding: const EdgeInsets.all(14.0),
          child: Row(
            children: [
              Container(
                padding: const EdgeInsets.all(11),
                decoration: BoxDecoration(
                  color: hasReturns
                      ? Colors.orange.shade100
                      : Colors.grey.shade100,
                  shape: BoxShape.circle,
                ),
                child: Icon(
                  Icons.assignment_return_rounded,
                  size: 26,
                  color: hasReturns
                      ? Colors.orange.shade800
                      : Colors.grey.shade500,
                ),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      context.tr('إدارة المرتجعات', 'Returns Management'),
                      style: const TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.bold,
                        fontFamily: 'Cairo',
                        color: Color(0xFF0D1B2A),
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      hasReturns
                          ? (isArabic
                          ? 'يوجد ${context.fmtNum(count)} طلب في انتظار المراجعة'
                          : '$count ${count == 1 ? 'request' : 'requests'} pending review')
                          : context.tr(
                        'لا توجد طلبات مرتجعات معلقة',
                        'No pending return requests',
                      ),
                      style: TextStyle(
                        fontSize: 12.5,
                        fontFamily: 'Cairo',
                        color: hasReturns
                            ? Colors.orange.shade700
                            : Colors.grey.shade600,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                  ],
                ),
              ),
              if (hasReturns)
                Column(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    Text(
                      context.tr('قيمة الاسترداد', 'Refund Value'),
                      style: const TextStyle(
                        fontSize: 10.5,
                        fontFamily: 'Cairo',
                        color: Colors.grey,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                    Text(
                      '${context.fmtNum(total.toStringAsFixed(2))} ${isArabic ? 'ج' : 'EGP'}',
                      style: TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.bold,
                        fontFamily: 'Cairo',
                        color: Colors.red.shade700,
                      ),
                    ),
                  ],
                )
              else
                Icon(
                  isArabic
                      ? Icons.chevron_left_rounded
                      : Icons.chevron_right_rounded,
                  textDirection: TextDirection.ltr,
                  size: 20,
                  color: Colors.grey,
                ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildOnDemandLiveBanner(BuildContext context) {
    final bool isArabic = context.isArabic;

    return StreamBuilder<QuerySnapshot>(
      stream:
      FirebaseFirestore.instance.collection('on_demand_orders').snapshots(),
      builder: (context, ordersSnap) {
        return StreamBuilder<QuerySnapshot>(
          stream: FirebaseFirestore.instance
              .collection('on_demand_staging')
              .snapshots(),
          builder: (context, stagingSnap) {
            int queuedBatchOrders = 0;
            int attentionOrders = 0;
            for (final doc in ordersSnap.data?.docs ?? []) {
              final data = doc.data() as Map<String, dynamic>;
              final st = (data['status'] ?? '').toString();
              if (st == 'pending') {
                queuedBatchOrders++;
              } else if (st == 'awaitingSupplier' ||
                  st == 'escalatedToBackup' ||
                  st == 'rescueNeeded' ||
                  st == 'supplierConfirmed') {
                attentionOrders++;
              }
            }

            int pendingStaging = 0;
            for (final doc in stagingSnap.data?.docs ?? []) {
              final data = doc.data() as Map<String, dynamic>;
              if ((data['status'] ?? '').toString() == 'pending') {
                pendingStaging++;
              }
            }

            return InkWell(
              onTap: () {
                HapticFeedback.selectionClick();
                Navigator.push(
                  context,
                  MaterialPageRoute(builder: (_) => const OnDemandHubScreen()),
                );
              },
              borderRadius: BorderRadius.circular(14),
              child: Container(
                padding:
                const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    colors: const [Color(0xFF0D1B2A), Color(0xFF102A43)],
                    begin:
                    isArabic ? Alignment.centerRight : Alignment.centerLeft,
                    end:
                    isArabic ? Alignment.centerLeft : Alignment.centerRight,
                  ),
                  borderRadius: BorderRadius.circular(14),
                  border:
                  Border.all(color: const Color(0xFFFF8C24), width: 1.4),
                ),
                child: Row(
                  children: [
                    Container(
                      padding: const EdgeInsets.all(9),
                      decoration: BoxDecoration(
                        color: const Color(0xFFFF8C24).withAlpha(38),
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: const Icon(
                        Icons.hub_rounded,
                        color: Color(0xFFFF8C24),
                        size: 22,
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            context.tr(
                              'غرفة عمليات التوريد والدفعات (لايف)',
                              'On-Demand & Batching Hub (Live)',
                            ),
                            style: const TextStyle(
                              fontFamily: 'Cairo',
                              fontSize: 13.5,
                              fontWeight: FontWeight.bold,
                              color: Colors.white,
                            ),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            isArabic
                                ? 'طابور الدفعة: ${context.fmtNum(queuedBatchOrders)} • متابعة: ${context.fmtNum(attentionOrders)} • استيراد AI: ${context.fmtNum(pendingStaging)}'
                                : 'Batch queue: $queuedBatchOrders • Follow-up: $attentionOrders • AI inbox: $pendingStaging',
                            style: const TextStyle(
                              fontFamily: 'Cairo',
                              fontSize: 11.2,
                              color: Color(0xFFFFD166),
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ],
                      ),
                    ),
                    Icon(
                      isArabic
                          ? Icons.chevron_left_rounded
                          : Icons.chevron_right_rounded,
                      textDirection: TextDirection.ltr,
                      color: const Color(0xFFFF8C24),
                      size: 22,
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

  @override
  Widget build(BuildContext context) {
    const Color bgColor = Color(0xFFF5F7FA);

    return Directionality(
      textDirection: context.appDirection,
      child: Scaffold(
        backgroundColor: bgColor,
        body: Column(
          children: [
            AdminDynamicHeader(
              profileImageUrl: profileImageUrl,
              onUpdateProfileImage: _updateProfileImage,
              onResetTestData: () => _resetTestData(context),
              onShowLowStock: (items) => _showLowStockSheet(context, items),
              onShowSystemSettings: _showSystemSettingsSheet,
              onShowSnackBar: _showCenterSnackBar,
            ),
            Expanded(
              child: SingleChildScrollView(
                padding: const EdgeInsets.symmetric(
                  horizontal: 16.0,
                  vertical: 16.0,
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    const StoreDailyPulseSection(),
                    const SizedBox(height: 18),
                    _buildSectionTitle(
                      context.tr('إحصائيات المخزن (لايف)', 'Live Stock Stats'),
                      Icons.analytics_rounded,
                    ),
                    StreamBuilder<QuerySnapshot>(
                      stream: FirebaseFirestore.instance
                          .collection('products')
                          .snapshots(),
                      builder: (context, productsSnapshot) {
                        return StreamBuilder<QuerySnapshot>(
                          stream: FirebaseFirestore.instance
                              .collection('categories')
                              .snapshots(),
                          builder: (context, categoriesSnapshot) {
                            int totalProducts = 0,
                                activeProducts = 0,
                                inactiveProducts = 0,
                                lowStockCount = 0;
                            final pDocs = productsSnapshot.data?.docs ?? [];
                            totalProducts = pDocs.length;
                            for (var doc in pDocs) {
                              final data = doc.data() as Map<String, dynamic>;
                              final bool isActive = data['isActive'] ?? true;
                              final double price =
                                  double.tryParse(data['price'].toString()) ??
                                      0;
                              final int stock = int.tryParse(
                                data['stockQuantity'].toString(),
                              ) ??
                                  0;
                              if (isActive) {
                                activeProducts++;
                              } else {
                                inactiveProducts++;
                              }
                              if (stock <= (price >= 1500 ? 2 : 5)) {
                                lowStockCount++;
                              }
                            }
                            final int totalCategories =
                                categoriesSnapshot.data?.docs.length ?? 0;

                            return Row(
                              mainAxisAlignment: MainAxisAlignment.spaceBetween,
                              children: [
                                Expanded(
                                  child: _buildPipelineStep(
                                    title: context.tr('إجمالي', 'Total'),
                                    icon: Icons.inventory_2_rounded,
                                    color: Colors.blue.shade700,
                                    count: context.fmtNum(totalProducts),
                                  ),
                                ),
                                const SizedBox(width: 4),
                                Expanded(
                                  child: _buildPipelineStep(
                                    title: context.tr('نشط', 'Active'),
                                    icon: Icons.check_circle_rounded,
                                    color: Colors.green,
                                    count: context.fmtNum(activeProducts),
                                  ),
                                ),
                                const SizedBox(width: 4),
                                Expanded(
                                  child: _buildPipelineStep(
                                    title: context.tr('غير نشط', 'Inactive'),
                                    icon: Icons.block_rounded,
                                    color: Colors.grey.shade600,
                                    count: context.fmtNum(inactiveProducts),
                                  ),
                                ),
                                const SizedBox(width: 4),
                                Expanded(
                                  child: _buildPipelineStep(
                                    title: context.tr('أقسام', 'Categories'),
                                    icon: Icons.category_rounded,
                                    color: Colors.purple,
                                    count: context.fmtNum(totalCategories),
                                  ),
                                ),
                                const SizedBox(width: 4),
                                Expanded(
                                  child: _buildPipelineStep(
                                    title: context.tr('نواقص', 'Low Stock'),
                                    icon: Icons.warning_rounded,
                                    color: Colors.red,
                                    count: context.fmtNum(lowStockCount),
                                  ),
                                ),
                              ],
                            );
                          },
                        );
                      },
                    ),
                    const SizedBox(height: 16),
                    _buildSectionTitle(
                      context.tr('متابعة الطلبات (Pipeline)', 'Orders Pipeline'),
                      Icons.track_changes_rounded,
                    ),
                    StreamBuilder<QuerySnapshot>(
                      stream: FirebaseFirestore.instance
                          .collection('orders')
                          .snapshots(),
                      builder: (context, snapshot) {
                        int newOrders = 0,
                            preparing = 0,
                            waybill = 0,
                            shipping = 0,
                            delivered = 0;
                        for (var doc in snapshot.data?.docs ?? []) {
                          final data = doc.data() as Map<String, dynamic>;
                          final String status =
                              data['status']?.toString().toLowerCase() ?? 'new';
                          if (status == 'new' ||
                              status == 'جديد' ||
                              status == 'pending') {
                            newOrders++;
                          } else if (status == 'preparing' ||
                              status == 'تجهيز' ||
                              status == 'processing' ||
                              status == 'جاري التجهيز') {
                            preparing++;
                          } else if (status == 'waybill' ||
                              status == 'بوليصة') {
                            waybill++;
                          } else if (status == 'shipping' ||
                              status == 'شحن' ||
                              status == 'shipped') {
                            shipping++;
                          } else if (status == 'delivered' ||
                              status == 'تم التسليم' ||
                              status == 'completed') {
                            delivered++;
                          }
                        }

                        return Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            Expanded(
                              child: _buildPipelineStep(
                                title: context.tr('جديدة', 'New'),
                                icon: Icons.new_releases_rounded,
                                color: Colors.redAccent,
                                count: context.fmtNum(newOrders),
                              ),
                            ),
                            const SizedBox(width: 4),
                            Expanded(
                              child: _buildPipelineStep(
                                title: context.tr('تجهيز', 'Prep'),
                                icon: Icons.inventory_rounded,
                                color: Colors.orange.shade700,
                                count: context.fmtNum(preparing),
                              ),
                            ),
                            const SizedBox(width: 4),
                            Expanded(
                              child: _buildPipelineStep(
                                title: context.tr('بوليصة', 'Waybill'),
                                icon: Icons.print_rounded,
                                color: Colors.lightBlue.shade700,
                                count: context.fmtNum(waybill),
                              ),
                            ),
                            const SizedBox(width: 4),
                            Expanded(
                              child: _buildPipelineStep(
                                title: context.tr('شحن', 'Shipping'),
                                icon: Icons.local_shipping_rounded,
                                color: Colors.deepPurple.shade500,
                                count: context.fmtNum(shipping),
                              ),
                            ),
                            const SizedBox(width: 4),
                            Expanded(
                              child: _buildPipelineStep(
                                title: context.tr('تسليم', 'Delivered'),
                                icon: Icons.handshake_rounded,
                                color: Colors.teal.shade600,
                                count: context.fmtNum(delivered),
                              ),
                            ),
                          ],
                        );
                      },
                    ),
                    const SizedBox(height: 16),

                    // شريط غرفة عمليات التوريد والدفعات (لايف)
                    _buildOnDemandLiveBanner(context),
                    const SizedBox(height: 12),

                    // كارت تنبيه المرتجعات المباشر
                    StreamBuilder<QuerySnapshot>(
                      stream: FirebaseFirestore.instance
                          .collection('return_requests')
                          .where('status', isEqualTo: 'Pending Approval')
                          .snapshots(),
                      builder: (context, snapshot) {
                        final rDocs = snapshot.data?.docs ?? [];
                        double totalRefund = 0.0;
                        for (var doc in rDocs) {
                          final data = doc.data() as Map<String, dynamic>;
                          totalRefund += double.tryParse(
                            (data['totalRefund'] ?? 0).toString(),
                          ) ??
                              0.0;
                        }
                        return _buildReturnsCard(
                          rDocs.length,
                          totalRefund,
                          context,
                        );
                      },
                    ),
                    const SizedBox(height: 22),

                    // مراكز التشغيل والإدارة الموحّدة (6 كروت ذكية)
                    _buildSectionTitle(
                      context.tr(
                        'مراكز التشغيل والإدارة الموحّدة',
                        'Unified Operations Hubs',
                      ),
                      Icons.dashboard_customize_rounded,
                    ),
                    GridView.count(
                      crossAxisCount: 2,
                      crossAxisSpacing: 12,
                      mainAxisSpacing: 12,
                      shrinkWrap: true,
                      physics: const NeverScrollableScrollPhysics(),
                      childAspectRatio: 1.04,
                      children: [
                        // 1. مركز الطلبات والتوريد والشحن
                        _buildUnifiedHubCard(
                          title: context.tr(
                            'الطلبات والتوريد والشحن',
                            'Orders & Shipping',
                          ),
                          subtitle: context.tr(
                            'الأونلاين، الدفعات، البوالص، المرتجعات',
                            'Orders, Batches, Waybills & Returns',
                          ),
                          icon: Icons.local_shipping_rounded,
                          color: const Color(0xFFFF8C24),
                          toolsCount: 6,
                          onTap: () => _openUnifiedHubModal(
                            title: context.tr(
                              'مركز الطلبات والتوريد والشحن',
                              'Orders, On-Demand & Shipping Hub',
                            ),
                            headerIcon: Icons.local_shipping_rounded,
                            accentColor: const Color(0xFFFF8C24),
                            items: [
                              _HubActionItem(
                                title: context.tr(
                                  'طلبات المتجر (الموحّدة)',
                                  'Store Orders',
                                ),
                                subtitle: context.tr(
                                  'متابعة وتجهيز أوردرات الأونلاين',
                                  'Manage online orders',
                                ),
                                icon: Icons.language_rounded,
                                color: Colors.orange.shade700,
                                onTap: () => Navigator.push(
                                  context,
                                  MaterialPageRoute(
                                    builder: (_) => BlocProvider(
                                      create: (_) =>
                                      getIt<AdminOrdersCubit>()
                                        ..fetchAllOrders(),
                                      child: const AdminOrdersScreen(),
                                    ),
                                  ),
                                ),
                              ),
                              _HubActionItem(
                                title: context.tr(
                                  'أوردرات التوريد والدفعات',
                                  'On-Demand Orders & Batches',
                                ),
                                subtitle: context.tr(
                                  'تأكيد الموردين، المندوب، وتوثيق QC',
                                  'Suppliers, Runner & QC',
                                ),
                                icon: Icons.schedule_send_rounded,
                                color: Colors.teal.shade700,
                                onTap: () => Navigator.push(
                                  context,
                                  MaterialPageRoute(
                                    builder: (_) => BlocProvider<OnDemandCubit>(
                                      create: (_) =>
                                      OnDemandCubit()..startWatching(),
                                      child: const OnDemandOrdersScreen(),
                                    ),
                                  ),
                                ),
                              ),
                              _HubActionItem(
                                title: context.tr(
                                  'غرفة عمليات التوريد (Hub)',
                                  'On-Demand Operations Hub',
                                ),
                                subtitle: context.tr(
                                  'موردون، مناديب، دفتر التوريد وأرباحه',
                                  'Suppliers, Runners & P&L',
                                ),
                                icon: Icons.hub_rounded,
                                color: const Color(0xFFFF8C24),
                                onTap: () => Navigator.push(
                                  context,
                                  MaterialPageRoute(
                                    builder: (_) => const OnDemandHubScreen(),
                                  ),
                                ),
                              ),
                              _HubActionItem(
                                title: context.tr(
                                  'بوالص الشحن (SideUp / بوسطة)',
                                  'Waybills',
                                ),
                                subtitle: context.tr(
                                  'إسناد وطباعة ومتابعة البوالص',
                                  'Assign & Print Waybills',
                                ),
                                icon: Icons.receipt_long_rounded,
                                color: Colors.deepPurple.shade600,
                                onTap: () => Navigator.push(
                                  context,
                                  MaterialPageRoute(
                                    builder: (_) => const WaybillsScreen(),
                                  ),
                                ),
                              ),
                              _HubActionItem(
                                title: context.tr(
                                  'شركات الشحن والعهدة',
                                  'Shipping Carriers',
                                ),
                                subtitle: context.tr(
                                  'حسابات ومستحقات شركات الشحن',
                                  'Courier Clearing & Accounts',
                                ),
                                icon: Icons.directions_car_rounded,
                                color: Colors.lightBlue.shade700,
                                onTap: () => Navigator.push(
                                  context,
                                  MaterialPageRoute(
                                    builder: (_) =>
                                    const ShippingCompaniesScreen(),
                                  ),
                                ),
                              ),
                              _HubActionItem(
                                title: context.tr(
                                  'إدارة المرتجعات والاسترداد',
                                  'Returns & Refunds',
                                ),
                                subtitle: context.tr(
                                  'مراجعة طلبات الاسترجاع والاستبدال',
                                  'Review return & refund requests',
                                ),
                                icon: Icons.assignment_return_rounded,
                                color: Colors.red.shade600,
                                onTap: () => Navigator.push(
                                  context,
                                  MaterialPageRoute(
                                    builder: (_) => const ManageReturnsScreen(),
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),

                        // 2. مركز الكاشير والمبيعات والعملاء
                        _buildUnifiedHubCard(
                          title: context.tr(
                            'الكاشير والمبيعات والعملاء',
                            'POS & Customers',
                          ),
                          subtitle: context.tr(
                            'نقطة البيع، فواتير المبيعات، العملاء',
                            'POS Cashier, Sales Invoices & Clients',
                          ),
                          icon: Icons.point_of_sale_rounded,
                          color: Colors.green.shade700,
                          toolsCount: 3,
                          onTap: () => _openUnifiedHubModal(
                            title: context.tr(
                              'مركز الكاشير والمبيعات والعملاء',
                              'POS, Sales & Customers Hub',
                            ),
                            headerIcon: Icons.point_of_sale_rounded,
                            accentColor: Colors.green.shade700,
                            items: [
                              _HubActionItem(
                                title: context.tr(
                                  'المبيعات المباشرة (POS)',
                                  'POS Sales',
                                ),
                                subtitle: context.tr(
                                  'مبيعات المقر والكاشير',
                                  'In-Store Cashier',
                                ),
                                icon: Icons.storefront_rounded,
                                color: Colors.green.shade600,
                                onTap: () => Navigator.push(
                                  context,
                                  MaterialPageRoute(
                                    builder: (_) => const PosScreen(),
                                  ),
                                ),
                              ),
                              _HubActionItem(
                                title: context.tr(
                                  'فواتير المبيعات',
                                  'Sales Invoices',
                                ),
                                subtitle: context.tr(
                                  'السجل المجمّع (المقر والأونلاين)',
                                  'POS & Online Invoices Log',
                                ),
                                icon: Icons.receipt_long_rounded,
                                color: Colors.teal.shade600,
                                onTap: () => Navigator.push(
                                  context,
                                  MaterialPageRoute(
                                    builder: (_) => const SalesInvoicesScreen(),
                                  ),
                                ),
                              ),
                              _HubActionItem(
                                title: context.tr('حسابات العملاء', 'Customers'),
                                subtitle: context.tr(
                                  'المدينون وأرصدة العملاء وكشوفهم',
                                  'Receivables & Customer Ledgers',
                                ),
                                icon: Icons.groups_rounded,
                                color: Colors.blueGrey,
                                onTap: () => Navigator.push(
                                  context,
                                  MaterialPageRoute(
                                    builder: (_) => const CustomersScreen(),
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),

                        // 3. مركز المخزون والكتالوج واستيراد AI
                        _buildUnifiedHubCard(
                          title: context.tr(
                            'المخزون والكتالوج و AI',
                            'Stock, Catalog & AI',
                          ),
                          subtitle: context.tr(
                            'المنتجات، استيراد AI، الأقسام، الجرد',
                            'Products, AI Staging, Sections & Audits',
                          ),
                          icon: Icons.inventory_2_rounded,
                          color: Colors.indigo.shade600,
                          toolsCount: 5,
                          onTap: () => _openUnifiedHubModal(
                            title: context.tr(
                              'مركز المخزون والكتالوج واستيراد AI',
                              'Stock, Catalog & AI Import Hub',
                            ),
                            headerIcon: Icons.inventory_2_rounded,
                            accentColor: Colors.indigo.shade600,
                            items: [
                              _HubActionItem(
                                title: context.tr(
                                  'صندوق استيراد الكتالوجات AI ✨',
                                  'AI Catalog Staging Inbox ✨',
                                ),
                                subtitle: context.tr(
                                  'اعتماد الأصناف الجديدة والحجر الصحي',
                                  'Approve AI items & Price Quarantine',
                                ),
                                icon: Icons.auto_awesome_motion_rounded,
                                color: Colors.indigo.shade600,
                                onTap: () => Navigator.push(
                                  context,
                                  MaterialPageRoute(
                                    builder: (_) => BlocProvider<OnDemandCubit>(
                                      create: (_) =>
                                      OnDemandCubit()..startWatching(),
                                      child: const OnDemandStagingInboxScreen(),
                                    ),
                                  ),
                                ),
                              ),
                              _HubActionItem(
                                title: context.tr(
                                  'إدارة منتجات المخزون',
                                  'Manage Products',
                                ),
                                subtitle: context.tr(
                                  'إضافة وتعديل وتسعير بضاعة المخزن',
                                  'Add, edit & price stock items',
                                ),
                                icon: Icons.format_list_bulleted_rounded,
                                color: Colors.amber.shade700,
                                onTap: () => Navigator.push(
                                  context,
                                  MaterialPageRoute(
                                    builder: (_) =>
                                    const ManageProductsScreen(),
                                  ),
                                ),
                              ),
                              _HubActionItem(
                                title: context.tr(
                                  'التصنيفات والأقسام',
                                  'Categories',
                                ),
                                subtitle: context.tr(
                                  'إدارة هيكلة المتجر',
                                  'Manage store sections',
                                ),
                                icon: Icons.category_rounded,
                                color: Colors.purple.shade600,
                                onTap: () => Navigator.push(
                                  context,
                                  MaterialPageRoute(
                                    builder: (_) =>
                                    const ManageCategoriesScreen(),
                                  ),
                                ),
                              ),
                              _HubActionItem(
                                title: context.tr(
                                  'إدارة الجرد والتوالف',
                                  'Inventory Audit',
                                ),
                                subtitle: context.tr(
                                  'اعتمادات الجرد وفروق المخزون',
                                  'Audit approvals & damages',
                                ),
                                icon: Icons.fact_check_rounded,
                                color: Colors.grey.shade800,
                                onTap: () => Navigator.push(
                                  context,
                                  MaterialPageRoute(
                                    builder: (_) =>
                                    const InventoryAuditScreen(),
                                  ),
                                ),
                              ),
                              _HubActionItem(
                                title: context.tr(
                                  'جرد فعلي (واجهة الموظف 👁️)',
                                  'Physical Audit (Staff View 👁️)',
                                ),
                                subtitle: context.tr(
                                  'شاشة جرد أمين المخزن',
                                  'Storekeeper stocktake screen',
                                ),
                                icon: Icons.qr_code_scanner,
                                color: Colors.pink.shade400,
                                onTap: () => Navigator.push(
                                  context,
                                  MaterialPageRoute(
                                    builder: (_) =>
                                    const StorekeeperAuditScreen(),
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),

                        // 4. مركز المشتريات والموردين الموحّد
                        _buildUnifiedHubCard(
                          title: context.tr(
                            'المشتريات والموردين',
                            'Purchases & Suppliers',
                          ),
                          subtitle: context.tr(
                            'فواتير AI ويدوي، سجل المشتريات، الموردون',
                            'AI/Manual Invoices, History & Suppliers',
                          ),
                          icon: Icons.shopping_cart_checkout_rounded,
                          color: Colors.deepPurple.shade600,
                          toolsCount: 5,
                          onTap: () => _openUnifiedHubModal(
                            title: context.tr(
                              'مركز المشتريات والموردين الموحّد',
                              'Unified Purchases & Suppliers Hub',
                            ),
                            headerIcon: Icons.shopping_cart_checkout_rounded,
                            accentColor: Colors.deepPurple.shade600,
                            items: [
                              _HubActionItem(
                                title: context.tr(
                                  'فاتورة مشتريات AI ✨',
                                  'AI Purchase ✨',
                                ),
                                subtitle: context.tr(
                                  'قراءة وإدخال الفاتورة بالذكاء الاصطناعي',
                                  'AI Invoice Scanner',
                                ),
                                icon: Icons.document_scanner_rounded,
                                color: Colors.deepPurple,
                                onTap: () => Navigator.push(
                                  context,
                                  MaterialPageRoute(
                                    builder: (_) => const AiPurchaseScreen(),
                                  ),
                                ),
                              ),
                              _HubActionItem(
                                title: context.tr(
                                  'فاتورة مشتريات يدوية',
                                  'Manual Purchase',
                                ),
                                subtitle: context.tr(
                                  'إدخال بضاعة مخزون يدوياً (FIFO)',
                                  'Manual FIFO stock entry',
                                ),
                                icon: Icons.edit_document,
                                color: Colors.blue.shade700,
                                onTap: () => Navigator.push(
                                  context,
                                  MaterialPageRoute(
                                    builder: (_) =>
                                    const ManualPurchaseScreen(),
                                  ),
                                ),
                              ),
                              _HubActionItem(
                                title: context.tr(
                                  'سجل فواتير المشتريات',
                                  'Purchase History',
                                ),
                                subtitle: context.tr(
                                  'أرشيف فواتير شراء البضاعة',
                                  'Stock purchase archive',
                                ),
                                icon: Icons.history_rounded,
                                color: Colors.indigo,
                                onTap: () => Navigator.push(
                                  context,
                                  MaterialPageRoute(
                                    builder: (_) =>
                                    const PurchasesHistoryScreen(),
                                  ),
                                ),
                              ),
                              _HubActionItem(
                                title: context.tr(
                                  'حسابات الموردين (المخزون)',
                                  'Stock Suppliers',
                                ),
                                subtitle: context.tr(
                                  'أرصدة ومديونيات وكشوف حساب الموردين',
                                  'Balances, payables & ledgers',
                                ),
                                icon: Icons.store_mall_directory_rounded,
                                color: Colors.brown.shade600,
                                onTap: () => Navigator.push(
                                  context,
                                  MaterialPageRoute(
                                    builder: (_) => const SupplierScreen(),
                                  ),
                                ),
                              ),
                              _HubActionItem(
                                title: context.tr(
                                  'موردو ومناديب التوريد (On-Demand)',
                                  'On-Demand Suppliers & Runners',
                                ),
                                subtitle: context.tr(
                                  'إدارة الموردين ومواعيد الدفعات والمناديب',
                                  'Suppliers, batch slots & runners',
                                ),
                                icon: Icons.hub_rounded,
                                color: const Color(0xFFFF8C24),
                                onTap: () => Navigator.push(
                                  context,
                                  MaterialPageRoute(
                                    builder: (_) => const OnDemandHubScreen(),
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),

                        // 5. المركز المالي والخزينة والشركاء
                        _buildUnifiedHubCard(
                          title: context.tr(
                            'المالية والخزينة والشركاء',
                            'Finance & Partners',
                          ),
                          subtitle: context.tr(
                            'الخزينة، الشركاء، المطابقة، التحصيل والـ QR',
                            'Treasury, Shares, Audit & Payment QR',
                          ),
                          icon: Icons.account_balance_rounded,
                          color: const Color(0xFF00796B),
                          toolsCount: 4,
                          onTap: () => _openUnifiedHubModal(
                            title: context.tr(
                              'المركز المالي والخزينة والشركاء',
                              'Treasury, Finance & Partners Hub',
                            ),
                            headerIcon: Icons.account_balance_rounded,
                            accentColor: const Color(0xFF00796B),
                            items: [
                              _HubActionItem(
                                title: context.tr(
                                  'المركز المالي والخزينة',
                                  'Treasury',
                                ),
                                subtitle: context.tr(
                                  'النقدية، المصروفات، وصافي الأرباح',
                                  'Cashflow, expenses & net profit',
                                ),
                                icon: Icons.account_balance_wallet_rounded,
                                color: Colors.green.shade800,
                                onTap: () => Navigator.push(
                                  context,
                                  MaterialPageRoute(
                                    builder: (_) => const TreasuryScreen(),
                                  ),
                                ),
                              ),
                              _HubActionItem(
                                title: context.tr(
                                  'إدارة الشركاء والأرباح',
                                  'Partners & Shares',
                                ),
                                subtitle: context.tr(
                                  'رأس المال والنسب وتوزيع التشغيل',
                                  'Capital, equity & ops shares',
                                ),
                                icon: Icons.handshake_rounded,
                                color: const Color(0xFF0D1B2A),
                                onTap: () => Navigator.push(
                                  context,
                                  MaterialPageRoute(
                                    builder: (_) =>
                                    const PartnersManagementScreen(),
                                  ),
                                ),
                              ),
                              _HubActionItem(
                                title: context.tr(
                                  'المطابقة والتدقيق المالي',
                                  'Financial Audit',
                                ),
                                subtitle: context.tr(
                                  'فحص العجز والزيادة والمطابقة الصفرية',
                                  'Cash & balance zero-discrepancy check',
                                ),
                                icon: Icons.fact_check_outlined,
                                color: const Color(0xFF00796B),
                                onTap: () => _showReconciliationDialog(context),
                              ),
                              _HubActionItem(
                                title: context.tr(
                                  'طرق الدفع والتحصيل والـ QR',
                                  'Payment Methods & QR',
                                ),
                                subtitle: context.tr(
                                  'إنستا باي والمحافظ الإلكترونية للعربون',
                                  'InstaPay & E-Wallets for deposits',
                                ),
                                icon: Icons.qr_code_2_rounded,
                                color: const Color(0xFFFF9F0A),
                                onTap: () =>
                                    _showPaymentGatewaysSettingsSheet(context),
                              ),
                            ],
                          ),
                        ),

                        // 6. الإعدادات الديناميكية والتسويق والإدارة
                        _buildUnifiedHubCard(
                          title: context.tr(
                            'الإعدادات والتسويق والإدارة',
                            'Config & Admin',
                          ),
                          subtitle: context.tr(
                            'إعدادات صفر ثوابت، ناصح، العروض، الصلاحيات',
                            'Master Config, Naaseh, Offers & Roles',
                          ),
                          icon: Icons.tune_rounded,
                          color: const Color(0xFF0D1B2A),
                          toolsCount: 8,
                          onTap: () => _openUnifiedHubModal(
                            title: context.tr(
                              'الإعدادات الديناميكية والتسويق والإدارة',
                              'Master Config, Marketing & Admin Hub',
                            ),
                            headerIcon: Icons.tune_rounded,
                            accentColor: const Color(0xFF0D1B2A),
                            items: [
                              _HubActionItem(
                                title: context.tr(
                                  'إعدادات المتجر والتوريد (صفر ثوابت)',
                                  'Master Store & Automation Config',
                                ),
                                subtitle: context.tr(
                                  'الشارات، العربون، مواعيد الدفعات، التسعير والـ TTL',
                                  'Badges, deposits, batches, pricing & TTL',
                                ),
                                icon: Icons.tune_rounded,
                                color: const Color(0xFFFF8C24),
                                onTap: () => Navigator.push(
                                  context,
                                  MaterialPageRoute(
                                    builder: (_) => BlocProvider<OnDemandCubit>(
                                      create: (_) =>
                                      OnDemandCubit()..startWatching(),
                                      child: const OnDemandSettingsScreen(),
                                    ),
                                  ),
                                ),
                              ),
                              _HubActionItem(
                                title: context.tr(
                                  'المساعد الذكي ناصح ✨',
                                  'AI Assistant Naaseh ✨',
                                ),
                                subtitle: context.tr(
                                  'الدعم الفني، السياسات، وإعدادات الصوت',
                                  'Support, policies & voice settings',
                                ),
                                icon: Icons.auto_awesome_rounded,
                                color: const Color(0xFF0D1B2A),
                                onTap: () => _showNaasehControlSheet(context),
                              ),
                              _HubActionItem(
                                title: context.tr(
                                  'الإعلانات والبانرات',
                                  'Banners & Ads',
                                ),
                                subtitle: context.tr(
                                  'إدارة بانرات الهوم',
                                  'Home storefront banners',
                                ),
                                icon: Icons.view_carousel_rounded,
                                color: Colors.pink.shade500,
                                onTap: () => Navigator.push(
                                  context,
                                  MaterialPageRoute(
                                    builder: (_) => const AdminBannerScreen(),
                                  ),
                                ),
                              ),
                              _HubActionItem(
                                title: context.tr(
                                  'كوبونات الخصم',
                                  'Promo Coupons',
                                ),
                                subtitle: context.tr(
                                  'إنشاء وإدارة التخفيضات',
                                  'Create & manage promo codes',
                                ),
                                icon: Icons.local_offer_rounded,
                                color: Colors.redAccent,
                                onTap: () => Navigator.push(
                                  context,
                                  MaterialPageRoute(
                                    builder: (_) => const AdminCouponsScreen(),
                                  ),
                                ),
                              ),
                              _HubActionItem(
                                title: context.tr(
                                  'شريط الأخبار الحي',
                                  'Live News Ticker',
                                ),
                                subtitle: context.tr(
                                  'التحكم المباشر وإعلان يدوي عاجل',
                                  'Live feed & custom notice',
                                ),
                                icon: Icons.campaign_rounded,
                                color: const Color(0xFF0056D2),
                                onTap: () => _showTickerControlSheet(context),
                              ),
                              _HubActionItem(
                                title: context.tr(
                                  'كاش باك الأمانة',
                                  'Honest CashBack',
                                ),
                                subtitle: context.tr(
                                  'نسبة الكاش باك والحد الأدنى للطلب',
                                  'CashBack rate & minimum order',
                                ),
                                icon: Icons.verified_rounded,
                                color: Colors.green.shade700,
                                onTap: () => _showCashbackControlSheet(context),
                              ),
                              _HubActionItem(
                                title: context.tr(
                                  'فريق العمل والصلاحيات',
                                  'Staff & Roles',
                                ),
                                subtitle: context.tr(
                                  'تخصيص الشاشات المسموحة للموظفين',
                                  'Manage staff screen permissions',
                                ),
                                icon: Icons.group_add_rounded,
                                color: Colors.blueGrey,
                                onTap: () => _showStaffManagementSheet(context),
                              ),
                              _HubActionItem(
                                title: context.tr(
                                  'تحديثات التطبيق',
                                  'App Updates',
                                ),
                                subtitle: context.tr(
                                  'رقم الإصدار وإرسال إشعار التحديث',
                                  'App version & update alert',
                                ),
                                icon: Icons.system_update_rounded,
                                color: const Color(0xFF0056D2),
                                onTap: () => Navigator.push(
                                  context,
                                  MaterialPageRoute(
                                    builder: (_) =>
                                    const AppUpdateAdminScreen(),
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 36),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
// ================== بداية الجزء الثاني (2 من 2) ==================

// ============================================================================
// نافذة إدارة بوابات الدفع والتحصيل والـ QR
// ============================================================================
class PaymentGatewaysBottomSheet extends StatefulWidget {
  const PaymentGatewaysBottomSheet({super.key});

  @override
  State<PaymentGatewaysBottomSheet> createState() =>
      _PaymentGatewaysBottomSheetState();
}

class _PaymentGatewaysBottomSheetState
    extends State<PaymentGatewaysBottomSheet> {
  bool isLoading = true;
  bool isSaving = false;
  String? internalMessage;
  bool isInternalError = false;

  String selectedWallet = 'orange';
  final TextEditingController orangePhoneController =
  TextEditingController(text: '01281776444');
  final TextEditingController vodafonePhoneController =
  TextEditingController(text: '01012345678');
  final TextEditingController etisalatPhoneController =
  TextEditingController(text: '01111111111');
  String? orangeQrUrl;
  String? vodafoneQrUrl;
  String? etisalatQrUrl;

  String selectedInstaPayBank = 'nbk';
  final TextEditingController nbkVpaController =
  TextEditingController(text: 'store@nbk');
  final TextEditingController ahlyVpaController =
  TextEditingController(text: 'store@ahly');
  String? nbkQrUrl;
  String? ahlyQrUrl;

  @override
  void initState() {
    super.initState();
    _loadPaymentSettings();
  }

  @override
  void dispose() {
    orangePhoneController.dispose();
    vodafonePhoneController.dispose();
    etisalatPhoneController.dispose();
    nbkVpaController.dispose();
    ahlyVpaController.dispose();
    super.dispose();
  }

  void _showInternalMessage(String msg, {bool isError = false}) {
    if (!mounted) return;
    setState(() {
      internalMessage = msg;
      isInternalError = isError;
    });
    Future.delayed(const Duration(seconds: 3), () {
      if (mounted) setState(() => internalMessage = null);
    });
  }

  Future<void> _loadPaymentSettings() async {
    try {
      final doc = await FirebaseFirestore.instance
          .collection('settings')
          .doc('payment_methods')
          .get();
      if (doc.exists && doc.data() != null) {
        final data = doc.data()!;
        setState(() {
          selectedWallet = data['selectedWallet'] ?? 'orange';
          orangePhoneController.text = data['orangePhone'] ?? '01281776444';
          vodafonePhoneController.text = data['vodafonePhone'] ?? '01012345678';
          etisalatPhoneController.text = data['etisalatPhone'] ?? '01111111111';
          orangeQrUrl = data['orangeQrUrl'];
          vodafoneQrUrl = data['vodafoneQrUrl'];
          etisalatQrUrl = data['etisalatQrUrl'];
          selectedInstaPayBank = data['selectedInstaPayBank'] ?? 'nbk';
          nbkVpaController.text = data['nbkVpa'] ?? 'store@nbk';
          ahlyVpaController.text = data['ahlyVpa'] ?? 'store@ahly';
          nbkQrUrl = data['nbkQrUrl'];
          ahlyQrUrl = data['ahlyQrUrl'];
        });
      }
    } catch (e) {
      debugPrint("Error loading payment settings: $e");
    } finally {
      if (mounted) setState(() => isLoading = false);
    }
  }

  Future<void> _uploadQrImage(String type) async {
    final bool isArabic = context.isArabicRead;
    final pickedFile = await ImagePicker()
        .pickImage(source: ImageSource.gallery, imageQuality: 70);
    if (pickedFile == null || !mounted) return;

    showDialog(
      context: context,
      barrierDismissible: false,
      builder: (_) => const Center(
        child: CircularProgressIndicator(color: Color(0xFFFF9F0A)),
      ),
    );

    try {
      final String fileName =
          'qrs/${type}_${DateTime.now().millisecondsSinceEpoch}.jpg';
      final TaskSnapshot snap = await FirebaseStorage.instance
          .ref(fileName)
          .putFile(File(pickedFile.path));
      final String downloadUrl = await snap.ref.getDownloadURL();

      setState(() {
        if (type == 'orange') orangeQrUrl = downloadUrl;
        if (type == 'vodafone') vodafoneQrUrl = downloadUrl;
        if (type == 'etisalat') etisalatQrUrl = downloadUrl;
        if (type == 'nbk') nbkQrUrl = downloadUrl;
        if (type == 'ahly') ahlyQrUrl = downloadUrl;
      });

      if (!mounted) return;
      Navigator.pop(context);
      _showInternalMessage(
        isArabic
            ? 'تم رفع صورة الـ QR بنجاح ✅'
            : 'QR image uploaded successfully ✅',
      );
    } catch (e) {
      if (!mounted) return;
      Navigator.pop(context);
      _showInternalMessage(
        isArabic ? 'خطأ في الرفع: $e' : 'Upload error: $e',
        isError: true,
      );
    }
  }

  Future<void> _saveSettings() async {
    final bool isArabic = context.isArabicRead;
    setState(() => isSaving = true);
    try {
      await FirebaseFirestore.instance
          .collection('settings')
          .doc('payment_methods')
          .set({
        'selectedWallet': selectedWallet,
        'orangePhone': orangePhoneController.text.trim(),
        'vodafonePhone': vodafonePhoneController.text.trim(),
        'etisalatPhone': etisalatPhoneController.text.trim(),
        'orangeQrUrl': orangeQrUrl,
        'vodafoneQrUrl': vodafoneQrUrl,
        'etisalatQrUrl': etisalatQrUrl,
        'selectedInstaPayBank': selectedInstaPayBank,
        'nbkVpa': nbkVpaController.text.trim(),
        'ahlyVpa': ahlyVpaController.text.trim(),
        'nbkQrUrl': nbkQrUrl,
        'ahlyQrUrl': ahlyQrUrl,
        'updatedAt': FieldValue.serverTimestamp(),
      }, SetOptions(merge: true));

      if (!mounted) return;
      _showInternalMessage(
        isArabic
            ? 'تم حفظ ونشر إعدادات الدفع بنجاح 🚀'
            : 'Payment settings saved and published 🚀',
      );

      await Future.delayed(const Duration(milliseconds: 1200));
      if (!mounted) return;
      Navigator.pop(context);
    } catch (e) {
      if (!mounted) return;
      _showInternalMessage(
        isArabic ? 'خطأ أثناء الحفظ: $e' : 'Save error: $e',
        isError: true,
      );
    } finally {
      if (mounted) setState(() => isSaving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final bool isArabic = context.isArabic;
    const Color primaryNavy = Color(0xFF0D1B2A);
    const Color brandOrange = Color(0xFFFF9F0A);

    return Directionality(
      textDirection: context.appDirection,
      child: Container(
        height: MediaQuery.of(context).size.height * 0.9,
        padding: EdgeInsets.only(
          bottom: MediaQuery.of(context).viewInsets.bottom,
          top: 16,
          left: 20,
          right: 20,
        ),
        decoration: const BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
        ),
        child: Column(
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
            const SizedBox(height: 16),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text(
                  context.tr(
                    'إدارة طرق الدفع والـ QR Codes',
                    'Payment Methods & QR Codes',
                  ),
                  style: const TextStyle(
                    fontFamily: 'Cairo',
                    fontSize: 18,
                    fontWeight: FontWeight.bold,
                    color: primaryNavy,
                  ),
                ),
                InkWell(
                  onTap: () => Navigator.pop(context),
                  child: Container(
                    height: 32,
                    width: 32,
                    decoration: BoxDecoration(
                      color: Colors.white,
                      borderRadius: BorderRadius.circular(8),
                      border: Border.all(color: Colors.black, width: 2),
                    ),
                    child:
                    const Icon(Icons.close, color: Colors.black, size: 20),
                  ),
                ),
              ],
            ),
            const Divider(height: 24),
            if (internalMessage != null)
              AnimatedContainer(
                duration: const Duration(milliseconds: 300),
                margin: const EdgeInsets.only(bottom: 16),
                padding:
                const EdgeInsets.symmetric(vertical: 12, horizontal: 16),
                decoration: BoxDecoration(
                  color: isInternalError
                      ? Colors.red.shade50
                      : Colors.green.shade50,
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(
                    color: isInternalError
                        ? Colors.red.shade300
                        : Colors.green.shade400,
                    width: 1.5,
                  ),
                ),
                child: Row(
                  children: [
                    Icon(
                      isInternalError
                          ? Icons.error_outline
                          : Icons.check_circle_outline,
                      color: isInternalError ? Colors.red : Colors.green,
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        internalMessage!,
                        style: TextStyle(
                          fontFamily: 'Cairo',
                          fontWeight: FontWeight.bold,
                          color: isInternalError
                              ? Colors.red.shade800
                              : Colors.green.shade800,
                          fontSize: 13,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            isLoading
                ? const Expanded(
              child: Center(
                child: CircularProgressIndicator(color: brandOrange),
              ),
            )
                : Expanded(
              child: SingleChildScrollView(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      context.tr(
                        'اختر المحفظة الإلكترونية النشطة للعملاء:',
                        'Select active e-wallet for customers:',
                      ),
                      style: const TextStyle(
                        fontFamily: 'Cairo',
                        fontWeight: FontWeight.bold,
                        fontSize: 15,
                        color: primaryNavy,
                      ),
                    ),
                    const SizedBox(height: 10),
                    Row(
                      children: [
                        Expanded(
                          child: _buildRadioChip(
                            context.tr('أورنج كاش', 'Orange Cash'),
                            'orange',
                            selectedWallet,
                                (val) => setState(() => selectedWallet = val),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: _buildRadioChip(
                            context.tr('فودافون كاش', 'Vodafone Cash'),
                            'vodafone',
                            selectedWallet,
                                (val) => setState(() => selectedWallet = val),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: _buildRadioChip(
                            context.tr('اتصالات كاش', 'Etisalat Cash'),
                            'etisalat',
                            selectedWallet,
                                (val) => setState(() => selectedWallet = val),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 16),
                    if (selectedWallet == 'orange') ...[
                      _buildTextField(
                        context.tr(
                          'رقم أورنج كاش التجاري',
                          'Orange Cash Merchant Number',
                        ),
                        orangePhoneController,
                      ),
                      const SizedBox(height: 10),
                      _buildQrUploadSection(
                        isArabic,
                        context.tr(
                          'صورة QR أورنج كاش',
                          'Orange Cash QR',
                        ),
                        orangeQrUrl,
                            () => _uploadQrImage('orange'),
                      ),
                    ] else if (selectedWallet == 'vodafone') ...[
                      _buildTextField(
                        context.tr(
                          'رقم فودافون كاش التجاري',
                          'Vodafone Cash Merchant Number',
                        ),
                        vodafonePhoneController,
                      ),
                      const SizedBox(height: 10),
                      _buildQrUploadSection(
                        isArabic,
                        context.tr(
                          'صورة QR فودافون كاش',
                          'Vodafone Cash QR',
                        ),
                        vodafoneQrUrl,
                            () => _uploadQrImage('vodafone'),
                      ),
                    ] else ...[
                      _buildTextField(
                        context.tr(
                          'رقم اتصالات كاش التجاري',
                          'Etisalat Cash Merchant Number',
                        ),
                        etisalatPhoneController,
                      ),
                      const SizedBox(height: 10),
                      _buildQrUploadSection(
                        isArabic,
                        context.tr(
                          'صورة QR اتصالات كاش',
                          'Etisalat Cash QR',
                        ),
                        etisalatQrUrl,
                            () => _uploadQrImage('etisalat'),
                      ),
                    ],
                    const Divider(height: 40),
                    Text(
                      context.tr(
                        'اختر حساب إنستا باي النشط للعملاء:',
                        'Select active InstaPay account for customers:',
                      ),
                      style: const TextStyle(
                        fontFamily: 'Cairo',
                        fontWeight: FontWeight.bold,
                        fontSize: 15,
                        color: primaryNavy,
                      ),
                    ),
                    const SizedBox(height: 10),
                    Row(
                      children: [
                        Expanded(
                          child: _buildRadioChip(
                            context.tr(
                              'بنك الكويت الوطني (NBK)',
                              'NBK Bank',
                            ),
                            'nbk',
                            selectedInstaPayBank,
                                (val) => setState(
                                  () => selectedInstaPayBank = val,
                            ),
                          ),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: _buildRadioChip(
                            context.tr(
                              'البنك الأهلي المصري',
                              'National Bank of Egypt',
                            ),
                            'ahly',
                            selectedInstaPayBank,
                                (val) => setState(
                                  () => selectedInstaPayBank = val,
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 16),
                    if (selectedInstaPayBank == 'nbk') ...[
                      _buildTextField(
                        context.tr(
                          'عنوان VPA لبنك الكويت الوطني',
                          'NBK VPA Address',
                        ),
                        nbkVpaController,
                      ),
                      const SizedBox(height: 10),
                      _buildQrUploadSection(
                        isArabic,
                        context.tr(
                          'صورة QR بنك الكويت الوطني',
                          'NBK QR Code',
                        ),
                        nbkQrUrl,
                            () => _uploadQrImage('nbk'),
                      ),
                    ] else ...[
                      _buildTextField(
                        context.tr(
                          'عنوان VPA للبنك الأهلي',
                          'NBE VPA Address',
                        ),
                        ahlyVpaController,
                      ),
                      const SizedBox(height: 10),
                      _buildQrUploadSection(
                        isArabic,
                        context.tr(
                          'صورة QR البنك الأهلي',
                          'NBE QR Code',
                        ),
                        ahlyQrUrl,
                            () => _uploadQrImage('ahly'),
                      ),
                    ],
                    const SizedBox(height: 30),
                  ],
                ),
              ),
            ),
            Container(
              padding: const EdgeInsets.symmetric(vertical: 16),
              child: ElevatedButton(
                style: ElevatedButton.styleFrom(
                  backgroundColor: brandOrange,
                  padding: const EdgeInsets.symmetric(vertical: 16),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(12),
                  ),
                ),
                onPressed: isSaving ? null : _saveSettings,
                child: isSaving
                    ? const SizedBox(
                  width: 24,
                  height: 24,
                  child: CircularProgressIndicator(
                    color: Colors.white,
                    strokeWidth: 2,
                  ),
                )
                    : Text(
                  context.tr(
                    'حفظ ونشر التعديلات للعملاء 🚀',
                    'Save & Publish to Customers 🚀',
                  ),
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
  }

  Widget _buildRadioChip(
      String label,
      String value,
      String groupValue,
      ValueChanged<String> onChanged,
      ) {
    final bool isSelected = value == groupValue;
    return InkWell(
      onTap: () => onChanged(value),
      borderRadius: BorderRadius.circular(12),
      child: Container(
        padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 8),
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: isSelected
              ? const Color(0xFFFF9F0A).withAlpha(25)
              : Colors.grey.shade100,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(
            color:
            isSelected ? const Color(0xFFFF9F0A) : Colors.grey.shade300,
            width: 1.5,
          ),
        ),
        child: Text(
          label,
          textAlign: TextAlign.center,
          style: TextStyle(
            fontFamily: 'Cairo',
            fontWeight: FontWeight.bold,
            fontSize: 12,
            color:
            isSelected ? const Color(0xFF0D1B2A) : Colors.grey.shade700,
          ),
        ),
      ),
    );
  }

  Widget _buildTextField(String label, TextEditingController controller) {
    return TextFormField(
      controller: controller,
      keyboardType: TextInputType.text,
      decoration: InputDecoration(
        labelText: label,
        labelStyle: const TextStyle(fontFamily: 'Cairo', fontSize: 13),
        border: OutlineInputBorder(borderRadius: BorderRadius.circular(10)),
        contentPadding:
        const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
      ),
    );
  }

  Widget _buildQrUploadSection(
      bool isArabic,
      String title,
      String? imageUrl,
      VoidCallback onUpload,
      ) {
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: Colors.grey.shade50,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: Colors.grey.shade300),
      ),
      child: Row(
        children: [
          Container(
            width: 60,
            height: 60,
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(8),
              border: Border.all(color: Colors.grey.shade300),
            ),
            child: imageUrl != null && imageUrl.isNotEmpty
                ? ClipRRect(
              borderRadius: BorderRadius.circular(8),
              child: Image.network(imageUrl, fit: BoxFit.cover),
            )
                : const Icon(Icons.qr_code, color: Colors.grey),
          ),
          const SizedBox(width: 16),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: const TextStyle(
                    fontFamily: 'Cairo',
                    fontWeight: FontWeight.bold,
                    fontSize: 13,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  isArabic
                      ? 'ارفع صورة الـ QR لكي تظهر للعميل أوتوماتيك'
                      : 'Upload QR image to show automatically to customers',
                  style: const TextStyle(
                    fontFamily: 'Cairo',
                    fontSize: 11,
                    color: Colors.grey,
                  ),
                ),
              ],
            ),
          ),
          ElevatedButton.icon(
            style: ElevatedButton.styleFrom(
              backgroundColor: const Color(0xFF0D1B2A),
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(8),
              ),
            ),
            onPressed: onUpload,
            icon: const Icon(Icons.upload, size: 16, color: Colors.white),
            label: Text(
              isArabic ? 'رفع صورة' : 'Upload',
              style: const TextStyle(
                fontFamily: 'Cairo',
                fontSize: 12,
                color: Colors.white,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

// ============================================================================
// نافذة المطابقة والتدقيق المالي
// ============================================================================
class ReconciliationBottomSheet extends StatefulWidget {
  const ReconciliationBottomSheet({super.key});

  @override
  State<ReconciliationBottomSheet> createState() =>
      _ReconciliationBottomSheetState();
}

class _ReconciliationBottomSheetState extends State<ReconciliationBottomSheet> {
  bool isLoading = true;
  double totalSales = 0,
      totalReceipts = 0,
      totalCustomerBalance = 0,
      expectedCash = 0,
      discrepancy = 0;
  String analysisNote = '';
  String errorMsg = '';

  @override
  void initState() {
    super.initState();
    _fetchReconciliationData();
  }

  Future<void> _fetchReconciliationData() async {
    final bool isArabic = context.isArabicRead;
    try {
      final ordersSnap = await FirebaseFirestore.instance
          .collection('orders')
          .where('status', isNotEqualTo: 'Cancelled')
          .get();
      final ledgerSnap =
      await FirebaseFirestore.instance.collection('ledger_entries').get();
      final customersSnap =
      await FirebaseFirestore.instance.collection('customers').get();

      double tSales = 0, tReceipts = 0, tBalance = 0;

      for (var doc in ordersSnap.docs) {
        tSales += double.tryParse(
          (doc.data()['totalPrice'] ?? doc.data()['totalAmount'] ?? 0)
              .toString(),
        ) ??
            0;
      }
      for (var doc in ledgerSnap.docs) {
        final data = doc.data();
        final String type = data['type'] ?? '';
        final double amt =
            double.tryParse((data['amount'] ?? 0).toString()) ?? 0;
        if (type == 'receipt' || type == 'income' || type == 'sale') {
          tReceipts += amt;
        }
      }
      for (var doc in customersSnap.docs) {
        tBalance +=
            double.tryParse((doc.data()['balance'] ?? 0).toString()) ?? 0;
      }

      final double tExpected = tSales - tBalance;
      final double tDiscrepancy = tReceipts - tExpected;
      String tNote = '';

      if (tDiscrepancy.abs() <= 5) {
        tNote = isArabic
            ? 'الحسابات مسطرة 100%. كل المبيعات إما دخلت الخزينة نقداً أو مسجلة كمديونية على العملاء.'
            : 'Accounts match 100%. All sales either entered treasury as cash or are recorded as customer receivables.';
      } else if (tDiscrepancy < -5) {
        tNote = isArabic
            ? '🚨 يوجد عجز في الخزينة!\nالمشكلة: في بضاعة طلعت واتسجلت مبيعات، لكن فلوسها لا دخلت الخزينة ولا اتسجلت مديونية على العميل.'
            : '🚨 Treasury shortage detected!\nCause: Goods were sold, but funds neither entered treasury nor were recorded as customer credit.';
      } else {
        tNote = isArabic
            ? '⚠️ يوجد زيادة غير مبررة في الخزينة!\nالمشكلة: في فلوس دخلت الدرج ومفيش فاتورة مبيعات تقابلها، أو العميل سدد دينه وإنت نسيت تنزله من رصيده.'
            : '⚠️ Unexplained treasury surplus detected!\nCause: Cash entered without a matching invoice, or a customer payment was not deducted from their balance.';
      }

      if (mounted) {
        setState(() {
          totalSales = tSales;
          totalReceipts = tReceipts;
          totalCustomerBalance = tBalance;
          expectedCash = tExpected;
          discrepancy = tDiscrepancy;
          analysisNote = tNote;
          isLoading = false;
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          errorMsg = e.toString();
          isLoading = false;
        });
      }
    }
  }

  Widget _buildReportRow(
      bool isArabic,
      String label,
      double amount,
      Color color, {
        bool isMinus = false,
      }) {
    final String currency = isArabic ? 'ج.م' : 'EGP';
    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        Text(
          label,
          style: const TextStyle(
            fontFamily: 'Cairo',
            fontSize: 13,
            fontWeight: FontWeight.bold,
          ),
        ),
        Text(
          '${isMinus ? '-' : ''}${AppLanguageHelper.formatNumbers(amount.toStringAsFixed(2), isArabic)} $currency',
          style: TextStyle(
            fontFamily: 'Cairo',
            fontSize: 15,
            fontWeight: FontWeight.bold,
            color: color,
          ),
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final bool isArabic = context.isArabic;
    final String currency = isArabic ? 'ج.م' : 'EGP';

    return Directionality(
      textDirection: context.appDirection,
      child: Container(
        padding: EdgeInsets.only(
          bottom: MediaQuery.of(context).viewInsets.bottom,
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
            const SizedBox(height: 16),
            Row(
              children: [
                Icon(
                  discrepancy.abs() <= 5
                      ? Icons.verified_user_rounded
                      : Icons.warning_rounded,
                  color: discrepancy.abs() <= 5 ? Colors.green : Colors.red,
                  size: 28,
                ),
                const SizedBox(width: 8),
                Text(
                  context.tr('التدقيق والمطابقة', 'Audit & Reconciliation'),
                  style: const TextStyle(
                    fontFamily: 'Cairo',
                    fontWeight: FontWeight.bold,
                    fontSize: 18,
                    color: Color(0xFF0D1B2A),
                  ),
                ),
                const Spacer(),
                InkWell(
                  onTap: () {
                    if (Navigator.canPop(context)) Navigator.pop(context);
                  },
                  child: Container(
                    height: 32,
                    width: 32,
                    decoration: BoxDecoration(
                      color: Colors.white,
                      border: Border.all(color: Colors.black, width: 2),
                    ),
                    child:
                    const Icon(Icons.close, color: Colors.black, size: 20),
                  ),
                ),
              ],
            ),
            const Divider(height: 16),
            if (isLoading)
              const Padding(
                padding: EdgeInsets.symmetric(vertical: 40),
                child: Center(
                  child: CircularProgressIndicator(color: Color(0xFF0D1B2A)),
                ),
              )
            else if (errorMsg.isNotEmpty)
              Padding(
                padding: const EdgeInsets.all(20),
                child: Text(
                  isArabic ? 'حدث خطأ: $errorMsg' : 'Error: $errorMsg',
                  style: const TextStyle(
                    fontFamily: 'Cairo',
                    color: Colors.red,
                  ),
                ),
              )
            else
              Flexible(
                child: SingleChildScrollView(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Container(
                        padding: const EdgeInsets.all(16),
                        decoration: BoxDecoration(
                          color: discrepancy.abs() <= 5
                              ? Colors.green.shade50
                              : Colors.red.shade50,
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(
                            color: discrepancy.abs() <= 5
                                ? Colors.green.shade200
                                : Colors.red.shade200,
                          ),
                        ),
                        child: Column(
                          children: [
                            Text(
                              discrepancy.abs() <= 5
                                  ? context.tr(
                                'مطابقة ممتازة (0.00)',
                                'Perfect Match (0.00)',
                              )
                                  : (isArabic
                                  ? 'نتيجة الفحص: ${discrepancy < 0 ? 'عجز في الخزينة' : 'زيادة في الخزينة'}'
                                  : 'Audit Result: ${discrepancy < 0 ? 'Treasury Shortage' : 'Treasury Surplus'}'),
                              style: TextStyle(
                                fontFamily: 'Cairo',
                                fontWeight: FontWeight.bold,
                                fontSize: 14,
                                color: discrepancy.abs() <= 5
                                    ? Colors.green.shade700
                                    : Colors.red.shade700,
                              ),
                            ),
                            const SizedBox(height: 8),
                            Text(
                              '${context.fmtNum(discrepancy.abs().toStringAsFixed(2))} $currency',
                              style: TextStyle(
                                fontFamily: 'Cairo',
                                fontWeight: FontWeight.bold,
                                fontSize: 28,
                                color: discrepancy.abs() <= 5
                                    ? Colors.green.shade700
                                    : Colors.red.shade700,
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 16),
                      Container(
                        padding: const EdgeInsets.all(16),
                        decoration: BoxDecoration(
                          color: discrepancy.abs() <= 5
                              ? Colors.green.shade50
                              : Colors.amber.shade50,
                          borderRadius: BorderRadius.circular(10),
                          border: Border.all(
                            color: discrepancy.abs() <= 5
                                ? Colors.green.shade200
                                : Colors.amber.shade300,
                          ),
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              children: [
                                Icon(
                                  Icons.lightbulb_outline,
                                  color: discrepancy.abs() <= 5
                                      ? Colors.green.shade700
                                      : Colors.brown.shade800,
                                  size: 20,
                                ),
                                const SizedBox(width: 8),
                                Text(
                                  context.tr(
                                    'التشخيص الآلي:',
                                    'Automated Diagnosis:',
                                  ),
                                  style: TextStyle(
                                    fontFamily: 'Cairo',
                                    fontWeight: FontWeight.bold,
                                    fontSize: 13,
                                    color: discrepancy.abs() <= 5
                                        ? Colors.green.shade700
                                        : Colors.brown.shade800,
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 8),
                            Text(
                              analysisNote,
                              style: TextStyle(
                                fontFamily: 'Cairo',
                                fontSize: 13,
                                color: discrepancy.abs() <= 5
                                    ? Colors.green.shade700
                                    : Colors.brown.shade800,
                                fontWeight: FontWeight.bold,
                                height: 1.5,
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 24),
                      Text(
                        context.tr(
                          'تفاصيل المعادلة المحاسبية:',
                          'Accounting Equation Details:',
                        ),
                        style: const TextStyle(
                          fontFamily: 'Cairo',
                          fontWeight: FontWeight.bold,
                          fontSize: 14,
                          color: Colors.grey,
                        ),
                      ),
                      const SizedBox(height: 12),
                      _buildReportRow(
                        isArabic,
                        context.tr('1. إجمالي المبيعات', '1. Total Sales'),
                        totalSales,
                        Colors.blue.shade700,
                      ),
                      const SizedBox(height: 4),
                      _buildReportRow(
                        isArabic,
                        context.tr(
                          '2. يخصم: ديون العملاء (الآجل)',
                          '2. Less: Customer Receivables',
                        ),
                        totalCustomerBalance,
                        Colors.orange.shade700,
                        isMinus: true,
                      ),
                      const Divider(height: 20),
                      _buildReportRow(
                        isArabic,
                        context.tr(
                          'المفروض يكون في الخزينة (=)',
                          'Expected Treasury Cash (=)',
                        ),
                        expectedCash,
                        Colors.black87,
                      ),
                      const SizedBox(height: 12),
                      _buildReportRow(
                        isArabic,
                        context.tr(
                          'الموجود بالخزينة فعلياً',
                          'Actual Treasury Cash',
                        ),
                        totalReceipts,
                        Colors.green.shade700,
                      ),
                      const Divider(height: 24),
                      ElevatedButton(
                        style: ElevatedButton.styleFrom(
                          backgroundColor: const Color(0xFF0D1B2A),
                          padding: const EdgeInsets.symmetric(vertical: 14),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(12),
                          ),
                        ),
                        onPressed: () {
                          if (Navigator.canPop(context)) Navigator.pop(context);
                        },
                        child: Text(
                          context.tr('إغلاق التقرير', 'Close Report'),
                          style: const TextStyle(
                            fontFamily: 'Cairo',
                            fontWeight: FontWeight.bold,
                            color: Colors.white,
                            fontSize: 16,
                          ),
                        ),
                      ),
                      const SizedBox(height: 20),
                    ],
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

// ============================================================================
// نافذة إدارة فريق العمل والصلاحيات
// ============================================================================
class StaffManagementBottomSheet extends StatefulWidget {
  const StaffManagementBottomSheet({super.key});

  @override
  State<StaffManagementBottomSheet> createState() =>
      _StaffManagementBottomSheetState();
}

class _StaffManagementBottomSheetState
    extends State<StaffManagementBottomSheet> {
  String? selectedUserEmail;
  String? selectedUserName;
  List<String> selectedPermissions = [];
  bool isSaving = false;
  bool isSuperAdmin = false;
  String? flashMessage;
  bool isErrorMsg = false;

  final Map<String, String> _allSystemScreens = {
    'aiPurchase': 'فاتورة مشتريات (AI)',
    'manualPurchase': 'فاتورة مشتريات (يدوي)',
    'purchasesHistory': 'سجل المشتريات',
    'partners': 'حسابات الموردين',
    'pos': 'المبيعات المباشرة (الكاشير)',
    'adminOrders': 'أوردرات الأونلاين',
    'salesInvoices': 'فواتير المبيعات',
    'customers': 'حسابات العملاء',
    'manageProducts': 'إدارة المنتجات',
    'manageCategories': 'التصنيفات والأقسام',
    'inventoryAudit': 'جرد المخزن',
    'shippingCompanies': 'شركات الشحن',
    'waybills': 'بوالص الشحن',
    'treasury': 'المركز المالي والخزينة',
    'reconciliation': 'المطابقة والتدقيق',
    'adminBanner': 'الإعلانات والبانرات',
    'manageCoupons': 'كوبونات الخصم',
  };

  final Map<String, String> _allSystemScreensEn = {
    'aiPurchase': 'Purchase Invoice (AI)',
    'manualPurchase': 'Purchase Invoice (Manual)',
    'purchasesHistory': 'Purchase History',
    'partners': 'Supplier Accounts',
    'pos': 'POS Sales (Cashier)',
    'adminOrders': 'Online Orders',
    'salesInvoices': 'Sales Invoices',
    'customers': 'Customer Accounts',
    'manageProducts': 'Manage Products',
    'manageCategories': 'Categories & Sections',
    'inventoryAudit': 'Inventory Audit',
    'shippingCompanies': 'Shipping Carriers',
    'waybills': 'Shipping Waybills',
    'treasury': 'Treasury & Finance',
    'reconciliation': 'Audit & Reconciliation',
    'adminBanner': 'Banners & Ads',
    'manageCoupons': 'Promo Coupons',
  };

  String _screenLabel(String key, bool isArabic) => isArabic
      ? (_allSystemScreens[key] ?? '')
      : (_allSystemScreensEn[key] ?? _allSystemScreens[key] ?? '');

  void _openUserSelectionModal() {
    final bool isArabic = context.isArabicRead;
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (c) => Directionality(
        textDirection: isArabic ? TextDirection.rtl : TextDirection.ltr,
        child: Container(
          height: MediaQuery.of(context).size.height * 0.75,
          padding: const EdgeInsets.all(20),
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
                  Text(
                    isArabic ? 'اختر حساب الموظف' : 'Select Staff Account',
                    style: const TextStyle(
                      fontFamily: 'Cairo',
                      fontWeight: FontWeight.bold,
                      fontSize: 18,
                      color: Color(0xFF0D1B2A),
                    ),
                  ),
                  InkWell(
                    onTap: () => Navigator.pop(c),
                    child: Container(
                      height: 32,
                      width: 32,
                      decoration: BoxDecoration(
                        color: Colors.white,
                        borderRadius: BorderRadius.circular(8),
                        border: Border.all(color: Colors.black, width: 2),
                      ),
                      child: const Icon(
                        Icons.close,
                        color: Colors.black,
                        size: 20,
                      ),
                    ),
                  ),
                ],
              ),
              const Divider(height: 20),
              Expanded(
                child: StreamBuilder<QuerySnapshot>(
                  stream: FirebaseFirestore.instance
                      .collection('users')
                      .snapshots(),
                  builder: (context, snap) {
                    if (snap.connectionState == ConnectionState.waiting) {
                      return const Center(
                        child: CircularProgressIndicator(color: Colors.orange),
                      );
                    }
                    final usersDocs = snap.data?.docs ?? [];
                    if (usersDocs.isEmpty) {
                      return Center(
                        child: Text(
                          isArabic ? 'لا يوجد مستخدمين' : 'No users found',
                          style: const TextStyle(fontFamily: 'Cairo'),
                        ),
                      );
                    }
                    return ListView.builder(
                      itemCount: usersDocs.length,
                      itemBuilder: (context, index) {
                        final doc = usersDocs[index];
                        final String email =
                            (doc.data() as Map)['email'] ?? doc.id;
                        final String name =
                            (doc.data() as Map)['name'] ?? email.split('@')[0];
                        return Card(
                          elevation: 0,
                          margin: const EdgeInsets.only(bottom: 12),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(12),
                            side: BorderSide(
                              color: Colors.orange.shade300,
                              width: 1.5,
                            ),
                          ),
                          child: ListTile(
                            contentPadding: const EdgeInsets.symmetric(
                              horizontal: 16,
                              vertical: 4,
                            ),
                            leading: CircleAvatar(
                              backgroundColor: Colors.orange.shade100,
                              child: Text(
                                name.isNotEmpty ? name[0].toUpperCase() : '?',
                                style: TextStyle(
                                  color: Colors.orange.shade800,
                                  fontWeight: FontWeight.bold,
                                ),
                              ),
                            ),
                            title: Text(
                              name,
                              style: const TextStyle(
                                fontFamily: 'Cairo',
                                fontWeight: FontWeight.bold,
                                fontSize: 15,
                              ),
                            ),
                            subtitle: Text(
                              email,
                              style: const TextStyle(
                                fontFamily: 'Cairo',
                                fontSize: 12,
                                color: Colors.black54,
                              ),
                            ),
                            trailing: Icon(
                              isArabic
                                  ? Icons.chevron_left_rounded
                                  : Icons.chevron_right_rounded,
                              textDirection: TextDirection.ltr,
                              size: 20,
                              color: Colors.orange,
                            ),
                            onTap: () {
                              Navigator.pop(c);
                              _selectUser(email, name);
                            },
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
      ),
    );
  }

  Future<void> _selectUser(String email, String name) async {
    setState(() {
      selectedUserEmail = email;
      selectedUserName = name;
      selectedPermissions = [];
      isSuperAdmin = false;
      flashMessage = null;
    });
    try {
      final doc = await FirebaseFirestore.instance
          .collection('staff_roles')
          .doc(email)
          .get();
      if (doc.exists && doc.data() != null) {
        final List<dynamic> allowed = doc.data()!['allowedScreens'] ?? [];
        setState(() {
          selectedPermissions = allowed.map((e) => e.toString()).toList();
          isSuperAdmin = doc.data()!['isAdmin'] ?? false;
        });
      }
    } catch (e) {
      debugPrint("Error fetching user roles: $e");
    }
  }

  Future<void> _savePermissions() async {
    final bool isArabic = context.isArabicRead;
    if (selectedUserEmail == null) {
      setState(() {
        flashMessage = isArabic
            ? 'يرجى اختيار الموظف أولاً'
            : 'Please select a staff member first';
        isErrorMsg = true;
      });
      Future.delayed(const Duration(seconds: 3), () {
        if (mounted) setState(() => flashMessage = null);
      });
      return;
    }

    setState(() {
      isSaving = true;
      flashMessage = null;
    });

    try {
      await FirebaseFirestore.instance
          .collection('staff_roles')
          .doc(selectedUserEmail)
          .set({
        'email': selectedUserEmail,
        'allowedScreens': isSuperAdmin
            ? _allSystemScreens.keys.toList()
            : selectedPermissions,
        'isAdmin': isSuperAdmin,
        'updatedAt': FieldValue.serverTimestamp(),
      }, SetOptions(merge: true));

      if (!mounted) return;
      setState(() {
        isSaving = false;
        flashMessage = isArabic
            ? 'تم حفظ الصلاحيات وتحديث النظام بنجاح ✅'
            : 'Permissions saved and updated successfully ✅';
        isErrorMsg = false;
      });
      Future.delayed(const Duration(seconds: 2), () {
        if (mounted && Navigator.canPop(context)) Navigator.pop(context);
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        isSaving = false;
        flashMessage = isArabic
            ? 'عفواً، حدث خطأ: $e'
            : 'Sorry, an error occurred: $e';
        isErrorMsg = true;
      });
      Future.delayed(const Duration(seconds: 4), () {
        if (mounted) setState(() => flashMessage = null);
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final bool isArabic = context.isArabic;

    return Directionality(
      textDirection: context.appDirection,
      child: Container(
        height: MediaQuery.of(context).size.height * 0.92,
        padding: EdgeInsets.only(
          bottom: MediaQuery.of(context).viewInsets.bottom,
          top: 16,
        ),
        decoration: const BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 20),
              child: Column(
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
                  const SizedBox(height: 16),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Text(
                        context.tr(
                          'إدارة فريق العمل والصلاحيات',
                          'Staff & Permissions',
                        ),
                        style: const TextStyle(
                          fontFamily: 'Cairo',
                          fontSize: 18,
                          fontWeight: FontWeight.bold,
                          color: Color(0xFF0D1B2A),
                        ),
                      ),
                      InkWell(
                        onTap: () {
                          if (Navigator.canPop(context)) Navigator.pop(context);
                        },
                        child: Container(
                          height: 32,
                          width: 32,
                          decoration: BoxDecoration(
                            color: Colors.white,
                            borderRadius: BorderRadius.circular(8),
                            border: Border.all(color: Colors.black, width: 2),
                          ),
                          child: const Icon(
                            Icons.close,
                            color: Colors.black,
                            size: 20,
                          ),
                        ),
                      ),
                    ],
                  ),
                  const Divider(height: 24),
                ],
              ),
            ),
            Expanded(
              child: SingleChildScrollView(
                padding: const EdgeInsets.symmetric(horizontal: 20),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    InkWell(
                      onTap: _openUserSelectionModal,
                      borderRadius: BorderRadius.circular(14),
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 16,
                          vertical: 16,
                        ),
                        decoration: BoxDecoration(
                          color: Colors.white,
                          borderRadius: BorderRadius.circular(14),
                          border: Border.all(
                            color: Colors.grey.shade400,
                            width: 1.5,
                          ),
                          boxShadow: [
                            BoxShadow(
                              color: Colors.black.withAlpha(8),
                              blurRadius: 8,
                              offset: const Offset(0, 3),
                            ),
                          ],
                        ),
                        child: Row(
                          children: [
                            Container(
                              padding: const EdgeInsets.all(10),
                              decoration: BoxDecoration(
                                color: Colors.blue.shade50,
                                shape: BoxShape.circle,
                              ),
                              child: Icon(
                                Icons.person_search_rounded,
                                color: Colors.blue.shade700,
                                size: 24,
                              ),
                            ),
                            const SizedBox(width: 16),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    selectedUserName ??
                                        context.tr(
                                          'انقر لاختيار الموظف',
                                          'Tap to select staff member',
                                        ),
                                    style: TextStyle(
                                      fontFamily: 'Cairo',
                                      fontWeight: FontWeight.bold,
                                      fontSize:
                                      selectedUserName == null ? 14 : 16,
                                      color: selectedUserName == null
                                          ? Colors.grey.shade600
                                          : Colors.black87,
                                    ),
                                  ),
                                  if (selectedUserEmail != null)
                                    Text(
                                      selectedUserEmail!,
                                      style: const TextStyle(
                                        fontFamily: 'Cairo',
                                        fontSize: 12,
                                        color: Colors.grey,
                                      ),
                                    ),
                                ],
                              ),
                            ),
                            Icon(
                              Icons.keyboard_arrow_down_rounded,
                              color: Colors.grey.shade600,
                            ),
                          ],
                        ),
                      ),
                    ),
                    const SizedBox(height: 20),
                    if (selectedUserEmail != null)
                      Container(
                        margin: const EdgeInsets.only(bottom: 20),
                        decoration: BoxDecoration(
                          color: isSuperAdmin
                              ? Colors.green.shade50
                              : Colors.grey.shade50,
                          borderRadius: BorderRadius.circular(14),
                          border: Border.all(
                            color: isSuperAdmin
                                ? Colors.green.shade400
                                : Colors.grey.shade300,
                            width: 1.5,
                          ),
                        ),
                        child: SwitchListTile(
                          contentPadding: const EdgeInsets.symmetric(
                            horizontal: 16,
                            vertical: 8,
                          ),
                          title: Text(
                            context.tr('مدير عام (Super Admin)', 'Super Admin'),
                            style: const TextStyle(
                              fontFamily: 'Cairo',
                              fontWeight: FontWeight.bold,
                              fontSize: 15,
                            ),
                          ),
                          subtitle: Text(
                            isSuperAdmin
                                ? context.tr(
                              'هذا المستخدم لديه وصول كامل لكل الشاشات',
                              'Full access to all system screens',
                            )
                                : context.tr(
                              'تفعيل لإعطاء صلاحيات كاملة',
                              'Enable to grant full access',
                            ),
                            style: TextStyle(
                              fontFamily: 'Cairo',
                              fontSize: 11,
                              color: isSuperAdmin
                                  ? Colors.green.shade700
                                  : Colors.grey,
                            ),
                          ),
                          value: isSuperAdmin,
                          activeThumbColor: Colors.green,
                          activeTrackColor: Colors.green.withAlpha(128),
                          secondary: Container(
                            padding: const EdgeInsets.all(8),
                            decoration: BoxDecoration(
                              color: isSuperAdmin
                                  ? Colors.green.shade100
                                  : Colors.grey.shade200,
                              shape: BoxShape.circle,
                            ),
                            child: Icon(
                              Icons.admin_panel_settings,
                              color: isSuperAdmin
                                  ? Colors.green.shade700
                                  : Colors.grey,
                            ),
                          ),
                          onChanged: (val) => setState(() {
                            isSuperAdmin = val;
                            if (val) {
                              selectedPermissions =
                                  _allSystemScreens.keys.toList();
                            } else {
                              selectedPermissions.clear();
                            }
                          }),
                        ),
                      ),
                    Row(
                      children: [
                        Icon(
                          Icons.checklist_rtl_rounded,
                          color: Colors.orange.shade700,
                          size: 20,
                        ),
                        const SizedBox(width: 8),
                        Text(
                          context.tr('الشاشات المسموح بها:', 'Allowed Screens:'),
                          style: TextStyle(
                            fontFamily: 'Cairo',
                            fontWeight: FontWeight.bold,
                            fontSize: 15,
                            color: Colors.orange.shade800,
                          ),
                        ),
                        if (isSuperAdmin)
                          Text(
                            context.tr(' (مفتوح بالكامل)', ' (Full Access)'),
                            style: const TextStyle(
                              fontFamily: 'Cairo',
                              fontSize: 12,
                              color: Colors.green,
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                      ],
                    ),
                    const SizedBox(height: 12),
                    Opacity(
                      opacity: isSuperAdmin ? 0.5 : 1.0,
                      child: AbsorbPointer(
                        absorbing: isSuperAdmin,
                        child: Container(
                          decoration: BoxDecoration(
                            color: Colors.white,
                            borderRadius: BorderRadius.circular(14),
                            border: Border.all(color: Colors.grey.shade300),
                          ),
                          child: ListView.separated(
                            shrinkWrap: true,
                            physics: const NeverScrollableScrollPhysics(),
                            padding: EdgeInsets.zero,
                            itemCount: _allSystemScreens.length,
                            separatorBuilder: (_, __) =>
                                Divider(height: 1, color: Colors.grey.shade200),
                            itemBuilder: (context, index) {
                              final String screenKey =
                              _allSystemScreens.keys.elementAt(index);
                              return SwitchListTile(
                                title: Text(
                                  _screenLabel(screenKey, isArabic),
                                  style: const TextStyle(
                                    fontFamily: 'Cairo',
                                    fontSize: 14,
                                    fontWeight: FontWeight.bold,
                                  ),
                                ),
                                value: selectedPermissions.contains(screenKey),
                                activeThumbColor: Colors.orange.shade600,
                                activeTrackColor: Colors.orange.shade300,
                                onChanged: (val) => setState(() {
                                  if (val) {
                                    selectedPermissions.add(screenKey);
                                  } else {
                                    selectedPermissions.remove(screenKey);
                                  }
                                }),
                              );
                            },
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(height: 30),
                    Text(
                      context.tr('فريق العمل الحالي:', 'Current Staff:'),
                      style: const TextStyle(
                        fontFamily: 'Cairo',
                        fontWeight: FontWeight.bold,
                        fontSize: 15,
                        color: Color(0xFF0D1B2A),
                      ),
                    ),
                    const SizedBox(height: 12),
                    StreamBuilder<QuerySnapshot>(
                      stream: FirebaseFirestore.instance
                          .collection('staff_roles')
                          .snapshots(),
                      builder: (context, snapshot) {
                        if (snapshot.connectionState ==
                            ConnectionState.waiting) {
                          return const Padding(
                            padding: EdgeInsets.all(20),
                            child: Center(child: CircularProgressIndicator()),
                          );
                        }
                        final docs = snapshot.data?.docs.toList() ?? [];
                        if (docs.isEmpty) {
                          return Center(
                            child: Text(
                              context.tr(
                                'لا توجد صلاحيات مخصصة حالياً',
                                'No custom roles assigned yet',
                              ),
                              style: const TextStyle(
                                fontFamily: 'Cairo',
                                color: Colors.grey,
                              ),
                            ),
                          );
                        }

                        docs.sort((a, b) {
                          final aData = a.data() as Map<String, dynamic>;
                          final bData = b.data() as Map<String, dynamic>;
                          final bool aIsAdmin = aData['isAdmin'] ?? false;
                          final bool bIsAdmin = bData['isAdmin'] ?? false;
                          if (aIsAdmin && !bIsAdmin) return -1;
                          if (!aIsAdmin && bIsAdmin) return 1;
                          return (aData['email'] ?? '')
                              .compareTo(bData['email'] ?? '');
                        });

                        return ListView.builder(
                          shrinkWrap: true,
                          physics: const NeverScrollableScrollPhysics(),
                          itemCount: docs.length,
                          itemBuilder: (context, index) {
                            final doc = docs[index];
                            final data = doc.data() as Map<String, dynamic>;
                            final List<dynamic> allowedKeys =
                                data['allowedScreens'] ?? [];
                            final bool adminRole = data['isAdmin'] ?? false;
                            final List<String> screenNames = allowedKeys
                                .map((k) =>
                                _screenLabel(k.toString(), isArabic))
                                .where((s) => s.isNotEmpty)
                                .toList();
                            String screensDisplay = adminRole
                                ? context.tr(
                              'كافة الصلاحيات (وصول كامل)',
                              'All Permissions (Full Access)',
                            )
                                : screenNames.join(isArabic ? '، ' : ', ');
                            if (screensDisplay.isEmpty) {
                              screensDisplay = context.tr(
                                'لا يوجد شاشات محددة',
                                'No screens assigned',
                              );
                            }

                            return Container(
                              margin: const EdgeInsets.only(bottom: 12),
                              padding: const EdgeInsets.all(16),
                              decoration: BoxDecoration(
                                color: adminRole
                                    ? Colors.green.shade50
                                    : Colors.white,
                                borderRadius: BorderRadius.circular(14),
                                border: Border.all(
                                  color: adminRole
                                      ? Colors.green.shade400
                                      : Colors.grey.shade300,
                                  width: 1.5,
                                ),
                              ),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Row(
                                    mainAxisAlignment:
                                    MainAxisAlignment.spaceBetween,
                                    children: [
                                      Expanded(
                                        child: Column(
                                          crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                          children: [
                                            Text(
                                              data['email']?.split('@')[0] ??
                                                  '',
                                              style: const TextStyle(
                                                fontFamily: 'Cairo',
                                                fontWeight: FontWeight.bold,
                                                fontSize: 16,
                                                color: Color(0xFF0D1B2A),
                                              ),
                                            ),
                                            Text(
                                              adminRole
                                                  ? context.tr(
                                                'الوظيفة: المدير العام',
                                                'Role: Super Admin',
                                              )
                                                  : context.tr(
                                                'الوظيفة: موظف نظام',
                                                'Role: System Staff',
                                              ),
                                              style: TextStyle(
                                                fontFamily: 'Cairo',
                                                fontSize: 12,
                                                color: adminRole
                                                    ? Colors.green.shade700
                                                    : Colors.blue.shade700,
                                                fontWeight: FontWeight.bold,
                                              ),
                                            ),
                                          ],
                                        ),
                                      ),
                                      IconButton(
                                        padding: EdgeInsets.zero,
                                        constraints: const BoxConstraints(),
                                        icon: const Icon(
                                          Icons.delete_outline,
                                          color: Colors.red,
                                          size: 24,
                                        ),
                                        onPressed: () => FirebaseFirestore
                                            .instance
                                            .collection('staff_roles')
                                            .doc(doc.id)
                                            .delete(),
                                      ),
                                    ],
                                  ),
                                  const Divider(height: 20),
                                  Text(
                                    context.tr(
                                      'الصلاحيات الممنوحة:',
                                      'Granted Permissions:',
                                    ),
                                    style: const TextStyle(
                                      fontFamily: 'Cairo',
                                      fontSize: 11,
                                      color: Colors.grey,
                                      fontWeight: FontWeight.bold,
                                    ),
                                  ),
                                  const SizedBox(height: 4),
                                  Text(
                                    screensDisplay,
                                    style: TextStyle(
                                      fontFamily: 'Cairo',
                                      fontSize: 13,
                                      color: adminRole
                                          ? Colors.green.shade800
                                          : Colors.black87,
                                      fontWeight: FontWeight.bold,
                                      height: 1.6,
                                    ),
                                  ),
                                ],
                              ),
                            );
                          },
                        );
                      },
                    ),
                    const SizedBox(height: 20),
                  ],
                ),
              ),
            ),
            Container(
              padding: const EdgeInsets.all(20),
              decoration: BoxDecoration(
                color: Colors.white,
                boxShadow: [
                  BoxShadow(
                    color: Colors.black.withAlpha(13),
                    blurRadius: 10,
                    offset: const Offset(0, -5),
                  ),
                ],
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (flashMessage != null)
                    AnimatedContainer(
                      duration: const Duration(milliseconds: 300),
                      margin: const EdgeInsets.only(bottom: 12),
                      padding: const EdgeInsets.symmetric(
                        vertical: 12,
                        horizontal: 16,
                      ),
                      decoration: BoxDecoration(
                        color: isErrorMsg
                            ? Colors.red.shade50
                            : Colors.green.shade50,
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(
                          color: isErrorMsg
                              ? Colors.red.shade300
                              : Colors.green.shade400,
                          width: 1.5,
                        ),
                      ),
                      child: Row(
                        children: [
                          Icon(
                            isErrorMsg
                                ? Icons.error_outline
                                : Icons.check_circle_outline,
                            color: isErrorMsg ? Colors.red : Colors.green,
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              flashMessage!,
                              style: TextStyle(
                                fontFamily: 'Cairo',
                                fontWeight: FontWeight.bold,
                                color: isErrorMsg
                                    ? Colors.red.shade800
                                    : Colors.green.shade800,
                                fontSize: 13,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ElevatedButton(
                    style: ElevatedButton.styleFrom(
                      backgroundColor: const Color(0xFF0D1B2A),
                      padding: const EdgeInsets.symmetric(vertical: 16),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(12),
                      ),
                    ),
                    onPressed: isSaving ? null : _savePermissions,
                    child: isSaving
                        ? const SizedBox(
                      width: 24,
                      height: 24,
                      child: CircularProgressIndicator(
                        color: Colors.white,
                        strokeWidth: 2,
                      ),
                    )
                        : Text(
                      context.tr(
                        'حفظ الصلاحيات للموظف',
                        'Save Staff Permissions',
                      ),
                      style: const TextStyle(
                        fontFamily: 'Cairo',
                        fontWeight: FontWeight.bold,
                        fontSize: 16,
                        color: Colors.white,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

// ============================================================================
// نافذة التحكم في شريط الأخبار الحي
// ============================================================================
class TickerControlBottomSheet extends StatefulWidget {
  const TickerControlBottomSheet({super.key});

  @override
  State<TickerControlBottomSheet> createState() =>
      _TickerControlBottomSheetState();
}

class _TickerControlBottomSheetState extends State<TickerControlBottomSheet> {
  bool isLoading = true;
  bool isSaving = false;
  String? internalMessage;
  bool isInternalError = false;
  bool isEnabled = true,
      showOrders = true,
      showReviews = true,
      showCoupons = true;
  final TextEditingController _announcementController = TextEditingController();

  @override
  void initState() {
    super.initState();
    _loadTickerSettings();
  }

  @override
  void dispose() {
    _announcementController.dispose();
    super.dispose();
  }

  void _showInternalMessage(String msg, {bool isError = false}) {
    if (!mounted) return;
    setState(() {
      internalMessage = msg;
      isInternalError = isError;
    });
    Future.delayed(const Duration(seconds: 3), () {
      if (mounted) setState(() => internalMessage = null);
    });
  }

  Future<void> _loadTickerSettings() async {
    try {
      final doc = await FirebaseFirestore.instance
          .collection('settings')
          .doc('ticker_settings')
          .get();
      if (doc.exists && doc.data() != null) {
        final data = doc.data()!;
        setState(() {
          isEnabled = data['isEnabled'] ?? true;
          showOrders = data['showOrders'] ?? true;
          showReviews = data['showReviews'] ?? true;
          showCoupons = data['showCoupons'] ?? true;
          _announcementController.text =
              (data['customAnnouncement'] ?? '').toString();
        });
      }
    } catch (e) {
      debugPrint("Error loading ticker settings: $e");
    } finally {
      if (mounted) setState(() => isLoading = false);
    }
  }

  Future<void> _saveTickerSettings() async {
    final bool isArabic = context.isArabicRead;
    setState(() => isSaving = true);
    try {
      await FirebaseFirestore.instance
          .collection('settings')
          .doc('ticker_settings')
          .set({
        'isEnabled': isEnabled,
        'showOrders': showOrders,
        'showReviews': showReviews,
        'showCoupons': showCoupons,
        'customAnnouncement': _announcementController.text.trim(),
        'updatedAt': FieldValue.serverTimestamp(),
      }, SetOptions(merge: true));

      if (!mounted) return;
      _showInternalMessage(
        isArabic
            ? 'تم حفظ وتحديث شريط الأخبار للعملاء فوراً 🚀'
            : 'Live news ticker updated for customers 🚀',
      );
      await Future.delayed(const Duration(milliseconds: 1100));
      if (!mounted) return;
      Navigator.pop(context);
    } catch (e) {
      if (!mounted) return;
      _showInternalMessage(
        isArabic ? 'خطأ أثناء الحفظ: $e' : 'Error while saving: $e',
        isError: true,
      );
    } finally {
      if (mounted) setState(() => isSaving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    const Color primaryNavy = Color(0xFF0D1B2A);
    const Color brandOrange = Color(0xFFFF9F0A);

    return Directionality(
      textDirection: context.appDirection,
      child: Container(
        padding: EdgeInsets.only(
          bottom: MediaQuery.of(context).viewInsets.bottom + 16,
          top: 16,
          left: 20,
          right: 20,
        ),
        decoration: const BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
        ),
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
            const SizedBox(height: 16),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Row(
                  children: [
                    const Icon(
                      Icons.campaign_rounded,
                      color: brandOrange,
                      size: 26,
                    ),
                    const SizedBox(width: 8),
                    Text(
                      context.tr(
                        'التحكم في شريط الأخبار الحي',
                        'Live News Ticker Control',
                      ),
                      style: const TextStyle(
                        fontFamily: 'Cairo',
                        fontSize: 17,
                        fontWeight: FontWeight.bold,
                        color: primaryNavy,
                      ),
                    ),
                  ],
                ),
                InkWell(
                  onTap: () => Navigator.pop(context),
                  child: Container(
                    height: 32,
                    width: 32,
                    decoration: BoxDecoration(
                      color: Colors.white,
                      borderRadius: BorderRadius.circular(8),
                      border: Border.all(color: Colors.black, width: 2),
                    ),
                    child:
                    const Icon(Icons.close, color: Colors.black, size: 20),
                  ),
                ),
              ],
            ),
            const Divider(height: 24),
            if (internalMessage != null)
              Container(
                margin: const EdgeInsets.only(bottom: 12),
                padding:
                const EdgeInsets.symmetric(vertical: 10, horizontal: 14),
                decoration: BoxDecoration(
                  color: isInternalError
                      ? Colors.red.shade50
                      : Colors.green.shade50,
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(
                    color: isInternalError
                        ? Colors.red.shade300
                        : Colors.green.shade400,
                  ),
                ),
                child: Text(
                  internalMessage!,
                  style: TextStyle(
                    fontFamily: 'Cairo',
                    fontWeight: FontWeight.bold,
                    fontSize: 13,
                    color: isInternalError
                        ? Colors.red.shade800
                        : Colors.green.shade800,
                  ),
                ),
              ),
            if (isLoading)
              const Padding(
                padding: EdgeInsets.symmetric(vertical: 40),
                child: Center(
                  child: CircularProgressIndicator(color: brandOrange),
                ),
              )
            else
              Flexible(
                child: SingleChildScrollView(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Container(
                        decoration: BoxDecoration(
                          color: isEnabled
                              ? Colors.green.shade50
                              : Colors.red.shade50,
                          borderRadius: BorderRadius.circular(14),
                          border: Border.all(
                            color: isEnabled
                                ? Colors.green.shade400
                                : Colors.red.shade300,
                            width: 1.5,
                          ),
                        ),
                        child: SwitchListTile(
                          title: Text(
                            context.tr(
                              'تفعيل شريط الأخبار للعملاء',
                              'Enable News Ticker for Customers',
                            ),
                            style: const TextStyle(
                              fontFamily: 'Cairo',
                              fontWeight: FontWeight.bold,
                              fontSize: 15,
                            ),
                          ),
                          subtitle: Text(
                            isEnabled
                                ? context.tr(
                              'الشريط ظاهر حالياً في الصفحة الرئيسية',
                              'Ticker is currently visible on the home screen',
                            )
                                : context.tr(
                              'الشريط مخفي عن جميع العملاء',
                              'Ticker is hidden from all customers',
                            ),
                            style: TextStyle(
                              fontFamily: 'Cairo',
                              fontSize: 12,
                              color: isEnabled
                                  ? Colors.green.shade700
                                  : Colors.red.shade700,
                            ),
                          ),
                          value: isEnabled,
                          activeThumbColor: Colors.green,
                          onChanged: (val) => setState(() => isEnabled = val),
                        ),
                      ),
                      const SizedBox(height: 16),
                      Text(
                        context.tr(
                          'مصادر الأخبار الحية المعروضة:',
                          'Displayed Live Feed Sources:',
                        ),
                        style: const TextStyle(
                          fontFamily: 'Cairo',
                          fontWeight: FontWeight.bold,
                          fontSize: 14,
                          color: primaryNavy,
                        ),
                      ),
                      const SizedBox(height: 8),
                      Container(
                        decoration: BoxDecoration(
                          color: Colors.grey.shade50,
                          borderRadius: BorderRadius.circular(14),
                          border: Border.all(color: Colors.grey.shade300),
                        ),
                        child: Column(
                          children: [
                            SwitchListTile(
                              title: Text(
                                context.tr(
                                  'إظهار الطلبات الجديدة والمُسلّمة 🛒',
                                  'Show new & delivered orders 🛒',
                                ),
                                style: const TextStyle(
                                  fontFamily: 'Cairo',
                                  fontWeight: FontWeight.bold,
                                  fontSize: 13,
                                ),
                              ),
                              value: showOrders,
                              activeThumbColor: brandOrange,
                              onChanged: isEnabled
                                  ? (val) => setState(() => showOrders = val)
                                  : null,
                            ),
                            const Divider(height: 1),
                            SwitchListTile(
                              title: Text(
                                context.tr(
                                  'إظهار تقييمات وتعليقات العملاء ⭐',
                                  'Show customer reviews & ratings ⭐',
                                ),
                                style: const TextStyle(
                                  fontFamily: 'Cairo',
                                  fontWeight: FontWeight.bold,
                                  fontSize: 13,
                                ),
                              ),
                              value: showReviews,
                              activeThumbColor: brandOrange,
                              onChanged: isEnabled
                                  ? (val) => setState(() => showReviews = val)
                                  : null,
                            ),
                            const Divider(height: 1),
                            SwitchListTile(
                              title: Text(
                                context.tr(
                                  'إظهار كوبونات الخصم النشطة 🎁',
                                  'Show active promo coupons 🎁',
                                ),
                                style: const TextStyle(
                                  fontFamily: 'Cairo',
                                  fontWeight: FontWeight.bold,
                                  fontSize: 13,
                                ),
                              ),
                              value: showCoupons,
                              activeThumbColor: brandOrange,
                              onChanged: isEnabled
                                  ? (val) => setState(() => showCoupons = val)
                                  : null,
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 16),
                      Text(
                        context.tr(
                          'إعلان يدوي عاجل (اختياري):',
                          'Custom Urgent Announcement (Optional):',
                        ),
                        style: const TextStyle(
                          fontFamily: 'Cairo',
                          fontWeight: FontWeight.bold,
                          fontSize: 14,
                          color: primaryNavy,
                        ),
                      ),
                      const SizedBox(height: 8),
                      TextFormField(
                        controller: _announcementController,
                        maxLines: 2,
                        decoration: InputDecoration(
                          hintText: context.tr(
                            'اكتب خبراً أو عرضاً خاصاً ليظهر في مقدمة الشريط فوراً (اتركه فارغاً لإخفائه)...',
                            'Write a special offer or news to appear first (leave empty to hide)...',
                          ),
                          hintStyle: const TextStyle(
                            fontFamily: 'Cairo',
                            fontSize: 12,
                            color: Colors.grey,
                          ),
                          border: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(12),
                          ),
                          focusedBorder: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(12),
                            borderSide: const BorderSide(
                              color: brandOrange,
                              width: 1.5,
                            ),
                          ),
                          suffixIcon: IconButton(
                            icon: const Icon(Icons.clear, color: Colors.grey),
                            onPressed: () => _announcementController.clear(),
                          ),
                        ),
                      ),
                      const SizedBox(height: 20),
                      ElevatedButton(
                        style: ElevatedButton.styleFrom(
                          backgroundColor: brandOrange,
                          padding: const EdgeInsets.symmetric(vertical: 14),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(12),
                          ),
                        ),
                        onPressed: isSaving ? null : _saveTickerSettings,
                        child: isSaving
                            ? const SizedBox(
                          width: 22,
                          height: 22,
                          child: CircularProgressIndicator(
                            color: Colors.white,
                            strokeWidth: 2,
                          ),
                        )
                            : Text(
                          context.tr(
                            'حفظ ونشر الإعدادات فوراً 🚀',
                            'Save & Publish Settings Now 🚀',
                          ),
                          style: const TextStyle(
                            fontFamily: 'Cairo',
                            fontWeight: FontWeight.bold,
                            fontSize: 15,
                            color: Colors.white,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

// ============================================================================
// شريط إحصائيات ونبض المتجر اليومي للأدمن
// ============================================================================
class StoreDailyPulseSection extends StatelessWidget {
  const StoreDailyPulseSection({super.key});

  DateTime? _parseDate(dynamic raw) {
    if (raw == null) return null;
    if (raw is Timestamp) return raw.toDate();
    if (raw is String && raw.isNotEmpty) return DateTime.tryParse(raw);
    return null;
  }

  bool _isSameDay(DateTime a, DateTime b) =>
      a.year == b.year && a.month == b.month && a.day == b.day;

  Widget _buildPulseStep({
    required String title,
    required IconData icon,
    required Color color,
    required String count,
  }) {
    return Container(
      padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 2),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: color.withAlpha(153), width: 1.5),
        boxShadow: [
          BoxShadow(
            color: color.withAlpha(12),
            blurRadius: 4,
            offset: const Offset(0, 2),
          ),
        ],
      ),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Icon(icon, color: color, size: 20),
          const SizedBox(height: 6),
          Text(
            count,
            style: TextStyle(
              color: color,
              fontSize: 14,
              fontWeight: FontWeight.bold,
              fontFamily: 'Cairo',
              height: 1.0,
            ),
          ),
          const SizedBox(height: 4),
          FittedBox(
            fit: BoxFit.scaleDown,
            child: Text(
              title,
              style: const TextStyle(
                fontFamily: 'Cairo',
                fontSize: 11,
                fontWeight: FontWeight.bold,
                color: Colors.black87,
              ),
              textAlign: TextAlign.center,
            ),
          ),
        ],
      ),
    );
  }

  void _showPulseDetailsSheet(
      BuildContext context, {
        required List todayRegisteredUsers,
        required List todayBuyersDetails,
        required double todayRevenue,
      }) {
    final bool isArabic = context.isArabicRead;
    final String currency = isArabic ? 'ج.م' : 'EGP';

    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (ctx) => Directionality(
        textDirection: isArabic ? TextDirection.rtl : TextDirection.ltr,
        child: Container(
          height: MediaQuery.of(context).size.height * 0.78,
          padding: const EdgeInsets.all(20),
          decoration: const BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
          ),
          child: Column(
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
              const SizedBox(height: 16),
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Row(
                    children: [
                      const Icon(
                        Icons.insights_rounded,
                        color: Color(0xFFFF9F0A),
                        size: 26,
                      ),
                      const SizedBox(width: 8),
                      Text(
                        isArabic
                            ? 'تقرير نبض المتجر اليوم'
                            : "Today's Store Pulse Report",
                        style: const TextStyle(
                          fontFamily: 'Cairo',
                          fontSize: 18,
                          fontWeight: FontWeight.bold,
                          color: Color(0xFF0D1B2A),
                        ),
                      ),
                    ],
                  ),
                  InkWell(
                    onTap: () => Navigator.pop(ctx),
                    child: Container(
                      height: 32,
                      width: 32,
                      decoration: BoxDecoration(
                        color: Colors.white,
                        borderRadius: BorderRadius.circular(8),
                        border: Border.all(color: Colors.black, width: 2),
                      ),
                      child: const Icon(
                        Icons.close,
                        color: Colors.black,
                        size: 20,
                      ),
                    ),
                  ),
                ],
              ),
              const Divider(height: 24),
              Expanded(
                child: SingleChildScrollView(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Container(
                        padding: const EdgeInsets.all(14),
                        decoration: BoxDecoration(
                          color: const Color(0xFF0D1B2A),
                          borderRadius: BorderRadius.circular(14),
                        ),
                        child: Row(
                          mainAxisAlignment: MainAxisAlignment.spaceAround,
                          children: [
                            Column(
                              children: [
                                Text(
                                  isArabic
                                      ? 'إجمالي مبيعات اليوم'
                                      : "Today's Total Sales",
                                  style: const TextStyle(
                                    fontFamily: 'Cairo',
                                    fontSize: 12,
                                    color: Colors.white70,
                                  ),
                                ),
                                const SizedBox(height: 4),
                                Text(
                                  '${AppLanguageHelper.formatNumbers(todayRevenue.toStringAsFixed(0), isArabic)} $currency',
                                  style: const TextStyle(
                                    fontFamily: 'Cairo',
                                    fontSize: 18,
                                    fontWeight: FontWeight.bold,
                                    color: Color(0xFFFF9F0A),
                                  ),
                                ),
                              ],
                            ),
                            Container(
                              width: 1,
                              height: 36,
                              color: Colors.white24,
                            ),
                            Column(
                              children: [
                                Text(
                                  isArabic
                                      ? 'مسجلون جدد اليوم'
                                      : 'New Signups Today',
                                  style: const TextStyle(
                                    fontFamily: 'Cairo',
                                    fontSize: 12,
                                    color: Colors.white70,
                                  ),
                                ),
                                const SizedBox(height: 4),
                                Text(
                                  isArabic
                                      ? '${AppLanguageHelper.formatNumbers(todayRegisteredUsers.length.toString(), true)} عميل'
                                      : '${todayRegisteredUsers.length} users',
                                  style: const TextStyle(
                                    fontFamily: 'Cairo',
                                    fontSize: 18,
                                    fontWeight: FontWeight.bold,
                                    color: Colors.lightGreenAccent,
                                  ),
                                ),
                              ],
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 20),
                      Text(
                        isArabic
                            ? 'المشترون اليوم (${AppLanguageHelper.formatNumbers(todayBuyersDetails.length.toString(), true)}):'
                            : "Today's Buyers (${todayBuyersDetails.length}):",
                        style: const TextStyle(
                          fontFamily: 'Cairo',
                          fontWeight: FontWeight.bold,
                          fontSize: 15,
                          color: Color(0xFF0D1B2A),
                        ),
                      ),
                      const SizedBox(height: 8),
                      if (todayBuyersDetails.isEmpty)
                        Padding(
                          padding: const EdgeInsets.symmetric(vertical: 12),
                          child: Text(
                            isArabic
                                ? 'لا توجد عمليات شراء مسجلة اليوم حتى الآن.'
                                : 'No purchases recorded today yet.',
                            style: const TextStyle(
                              fontFamily: 'Cairo',
                              fontSize: 13,
                              color: Colors.grey,
                            ),
                          ),
                        )
                      else
                        ...todayBuyersDetails.map((item) {
                          final buyer = item as Map;
                          final bool isNew = buyer['isNewBuyer'] == true;
                          final double spent =
                              (buyer['todaySpent'] as num?)?.toDouble() ?? 0.0;
                          return Container(
                            margin: const EdgeInsets.only(bottom: 8),
                            padding: const EdgeInsets.all(12),
                            decoration: BoxDecoration(
                              color: isNew
                                  ? Colors.green.shade50
                                  : Colors.blue.shade50,
                              borderRadius: BorderRadius.circular(12),
                              border: Border.all(
                                color: isNew
                                    ? Colors.green.shade300
                                    : Colors.blue.shade300,
                              ),
                            ),
                            child: Row(
                              children: [
                                CircleAvatar(
                                  backgroundColor: isNew
                                      ? Colors.green
                                      : Colors.blue.shade700,
                                  radius: 18,
                                  child: Icon(
                                    isNew
                                        ? Icons.fiber_new_rounded
                                        : Icons.repeat_rounded,
                                    color: Colors.white,
                                    size: 18,
                                  ),
                                ),
                                const SizedBox(width: 10),
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment:
                                    CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        '${buyer['name'] ?? (isArabic ? 'عميل' : 'Customer')}',
                                        style: const TextStyle(
                                          fontFamily: 'Cairo',
                                          fontWeight: FontWeight.bold,
                                          fontSize: 13,
                                        ),
                                      ),
                                      Text(
                                        '${buyer['phone'] ?? ''} • ${isNew ? (isArabic ? 'عميل جديد (أول طلب)' : 'New customer (1st order)') : (isArabic ? 'عميل عائد (${AppLanguageHelper.formatNumbers('${buyer['totalOrders']}', true)} طلبات)' : 'Returning (${buyer['totalOrders']} orders)')}',
                                        style: TextStyle(
                                          fontFamily: 'Cairo',
                                          fontSize: 11,
                                          color: isNew
                                              ? Colors.green.shade800
                                              : Colors.blue.shade800,
                                          fontWeight: FontWeight.bold,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                                Text(
                                  '${AppLanguageHelper.formatNumbers(spent.toStringAsFixed(0), isArabic)} $currency',
                                  style: const TextStyle(
                                    fontFamily: 'Cairo',
                                    fontWeight: FontWeight.bold,
                                    fontSize: 13,
                                    color: Color(0xFF0D1B2A),
                                  ),
                                ),
                              ],
                            ),
                          );
                        }),
                      const SizedBox(height: 20),
                      Text(
                        isArabic
                            ? 'الحسابات المسجلة اليوم (${AppLanguageHelper.formatNumbers(todayRegisteredUsers.length.toString(), true)}):'
                            : 'Registered Today (${todayRegisteredUsers.length}):',
                        style: const TextStyle(
                          fontFamily: 'Cairo',
                          fontWeight: FontWeight.bold,
                          fontSize: 15,
                          color: Color(0xFF0D1B2A),
                        ),
                      ),
                      const SizedBox(height: 8),
                      if (todayRegisteredUsers.isEmpty)
                        Padding(
                          padding: const EdgeInsets.symmetric(vertical: 12),
                          child: Text(
                            isArabic
                                ? 'لا يوجد مسجلون جدد اليوم حتى الآن.'
                                : 'No new registrations today yet.',
                            style: const TextStyle(
                              fontFamily: 'Cairo',
                              fontSize: 13,
                              color: Colors.grey,
                            ),
                          ),
                        )
                      else
                        ...todayRegisteredUsers.map((item) {
                          final u = item as Map;
                          return ListTile(
                            contentPadding:
                            const EdgeInsets.symmetric(horizontal: 8),
                            leading: const CircleAvatar(
                              backgroundColor: Color(0xFF0D1B2A),
                              radius: 16,
                              child: Icon(
                                Icons.person_add_alt_1_rounded,
                                color: Color(0xFFFF9F0A),
                                size: 16,
                              ),
                            ),
                            title: Text(
                              '${u['name'] ?? (isArabic ? 'مستخدم جديد' : 'New User')}',
                              style: const TextStyle(
                                fontFamily: 'Cairo',
                                fontWeight: FontWeight.bold,
                                fontSize: 13,
                              ),
                            ),
                            subtitle: Text(
                              '${u['email'] ?? ''}',
                              style: const TextStyle(
                                fontFamily: 'Cairo',
                                fontSize: 11,
                                color: Colors.grey,
                              ),
                            ),
                          );
                        }),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final DateTime now = DateTime.now();
    final DateTime startOfToday = DateTime(now.year, now.month, now.day);

    return StreamBuilder<QuerySnapshot>(
      stream: FirebaseFirestore.instance.collection('users').snapshots(),
      builder: (context, usersSnap) {
        return StreamBuilder<QuerySnapshot>(
          stream: FirebaseFirestore.instance.collection('orders').snapshots(),
          builder: (context, ordersSnap) {
            int totalCustomers = 0, registeredToday = 0;
            final List todayRegisteredList = [];

            for (var doc in usersSnap.data?.docs ?? []) {
              final data = doc.data() as Map;
              if ((data['role'] ?? 'customer').toString().toLowerCase() ==
                  'admin') {
                continue;
              }
              totalCustomers++;
              final DateTime? created = _parseDate(data['createdAt']);
              if (created != null && _isSameDay(created, now)) {
                registeredToday++;
                todayRegisteredList.add({
                  'name': (data['name'] ?? 'مستخدم جديد').toString(),
                  'email': (data['email'] ?? '').toString(),
                });
              }
            }

            final Set historicalBuyers = {};
            final Map allTimeOrderCount = {};
            final Map todayBuyersMap = {};
            double todayRevenue = 0.0;
            int todayOrdersCount = 0;

            for (var doc in ordersSnap.data?.docs ?? []) {
              final data = doc.data() as Map;
              final String status =
              (data['status'] ?? '').toString().toLowerCase();
              if (status == 'cancelled' || status == 'ملغي') continue;

              final shipping = data['shippingAddress'] is Map
                  ? data['shippingAddress'] as Map
                  : null;
              final String userId = (data['userId'] ?? '').toString().trim();
              final String phone =
              (shipping?['phone'] ?? data['phone'] ?? '').toString().trim();
              final String buyerKey = userId.isNotEmpty
                  ? userId
                  : (phone.isNotEmpty ? phone : doc.id);
              allTimeOrderCount[buyerKey] =
                  (allTimeOrderCount[buyerKey] ?? 0) + 1;

              final DateTime? orderDate =
              _parseDate(data['createdAt'] ?? data['orderDate']);
              if (orderDate != null && orderDate.isBefore(startOfToday)) {
                historicalBuyers.add(buyerKey);
              } else if (orderDate != null && _isSameDay(orderDate, now)) {
                todayOrdersCount++;
                final double amount = double.tryParse(
                  (data['totalPrice'] ?? data['totalAmount'] ?? 0)
                      .toString(),
                ) ??
                    0.0;
                todayRevenue += amount;
                String name =
                (shipping?['fullName'] ?? data['customerName'] ?? 'عميل')
                    .toString()
                    .trim();
                if (name.isEmpty || name == 'عميل') name = 'عميل المتجر';
                if (!todayBuyersMap.containsKey(buyerKey)) {
                  todayBuyersMap[buyerKey] = {
                    'name': name,
                    'phone': phone,
                    'todaySpent': amount,
                  };
                } else {
                  final existing = todayBuyersMap[buyerKey] as Map;
                  existing['todaySpent'] =
                      ((existing['todaySpent'] as num?)?.toDouble() ?? 0.0) +
                          amount;
                }
              }
            }

            int newBuyersToday = 0, returningBuyersToday = 0;
            final List todayBuyersDetails = [];
            todayBuyersMap.forEach((key, value) {
              final info = value as Map;
              final bool isNew = !historicalBuyers.contains(key);
              if (isNew) {
                newBuyersToday++;
              } else {
                returningBuyersToday++;
              }
              todayBuyersDetails.add({
                'name': info['name'],
                'phone': info['phone'],
                'todaySpent': info['todaySpent'],
                'isNewBuyer': isNew,
                'totalOrders': allTimeOrderCount[key] ?? 1,
              });
            });

            final bool isArabic = context.isArabic;

            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Padding(
                  padding: const EdgeInsets.only(bottom: 12),
                  child: Row(
                    children: [
                      const Icon(
                        Icons.monitor_heart_rounded,
                        size: 22,
                        color: Color(0xFF0D1B2A),
                      ),
                      const SizedBox(width: 8),
                      Text(
                        context.tr(
                          'نبض المتجر اليومي (لايف)',
                          'Daily Store Pulse (Live)',
                        ),
                        style: const TextStyle(
                          fontFamily: 'Cairo',
                          fontWeight: FontWeight.bold,
                          fontSize: 16,
                          color: Color(0xFF0D1B2A),
                        ),
                      ),
                    ],
                  ),
                ),
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Expanded(
                      child: _buildPulseStep(
                        title: context.tr('المستخدمون', 'Users'),
                        icon: Icons.people_alt_rounded,
                        color: const Color(0xFF0D1B2A),
                        count: context.fmtNum(totalCustomers),
                      ),
                    ),
                    const SizedBox(width: 4),
                    Expanded(
                      child: _buildPulseStep(
                        title: context.tr('مسجلون اليوم', 'Joined'),
                        icon: Icons.person_add_rounded,
                        color: Colors.teal.shade700,
                        count: context.fmtNum(registeredToday),
                      ),
                    ),
                    const SizedBox(width: 4),
                    Expanded(
                      child: _buildPulseStep(
                        title: context.tr('مشترون اليوم', 'Buyers'),
                        icon: Icons.shopping_bag_rounded,
                        color: const Color(0xFF0056D2),
                        count: context.fmtNum(todayBuyersMap.length),
                      ),
                    ),
                    const SizedBox(width: 4),
                    Expanded(
                      child: _buildPulseStep(
                        title: context.tr('عميل جديد', 'New'),
                        icon: Icons.fiber_new_rounded,
                        color: Colors.green.shade700,
                        count: context.fmtNum(newBuyersToday),
                      ),
                    ),
                    const SizedBox(width: 4),
                    Expanded(
                      child: _buildPulseStep(
                        title: context.tr('عميل عائد', 'Returning'),
                        icon: Icons.repeat_rounded,
                        color: const Color(0xFFD97706),
                        count: context.fmtNum(returningBuyersToday),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                InkWell(
                  onTap: () => _showPulseDetailsSheet(
                    context,
                    todayRegisteredUsers: todayRegisteredList,
                    todayBuyersDetails: todayBuyersDetails,
                    todayRevenue: todayRevenue,
                  ),
                  borderRadius: BorderRadius.circular(12),
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 14,
                      vertical: 10,
                    ),
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        colors: const [Color(0xFF0D1B2A), Color(0xFF1B263B)],
                        begin: isArabic
                            ? Alignment.centerRight
                            : Alignment.centerLeft,
                        end: isArabic
                            ? Alignment.centerLeft
                            : Alignment.centerRight,
                      ),
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(
                        color: const Color(0xFFFF9F0A),
                        width: 1.2,
                      ),
                    ),
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Row(
                          children: [
                            const Icon(
                              Icons.bolt_rounded,
                              color: Color(0xFFFF9F0A),
                              size: 18,
                            ),
                            const SizedBox(width: 6),
                            Text(
                              isArabic
                                  ? 'مبيعات اليوم: ${context.fmtNum(todayRevenue.toStringAsFixed(0))} ج.م (${context.fmtNum(todayOrdersCount)} طلب)'
                                  : "Today's Sales: ${todayRevenue.toStringAsFixed(0)} EGP ($todayOrdersCount orders)",
                              style: const TextStyle(
                                fontFamily: 'Cairo',
                                fontSize: 12,
                                fontWeight: FontWeight.bold,
                                color: Colors.white,
                              ),
                            ),
                          ],
                        ),
                        Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text(
                              context.tr('ملخص اليوم', 'Summary'),
                              style: const TextStyle(
                                fontFamily: 'Cairo',
                                fontSize: 12,
                                fontWeight: FontWeight.bold,
                                color: Color(0xFFFF9F0A),
                              ),
                            ),
                            const SizedBox(width: 2),
                            Icon(
                              isArabic
                                  ? Icons.chevron_left_rounded
                                  : Icons.chevron_right_rounded,
                              textDirection: TextDirection.ltr,
                              size: 18,
                              color: const Color(0xFFFF9F0A),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            );
          },
        );
      },
    );
  }
}

// ============================================================================
// نافذة التحكم في كاش باك الأمانة
// ============================================================================
class CashbackControlBottomSheet extends StatefulWidget {
  const CashbackControlBottomSheet({super.key});

  @override
  State<CashbackControlBottomSheet> createState() =>
      _CashbackControlBottomSheetState();
}

class _CashbackControlBottomSheetState
    extends State<CashbackControlBottomSheet> {
  bool isLoading = true,
      isSaving = false,
      isInternalError = false,
      isCashbackEnabled = true;
  String? internalMessage;
  final TextEditingController _percentageController =
  TextEditingController(text: '3');
  final TextEditingController _maxCashbackController =
  TextEditingController(text: '150');
  final TextEditingController _minOrderController =
  TextEditingController(text: '500');
  final TextEditingController _minOrdersCountController =
  TextEditingController(text: '0');

  @override
  void initState() {
    super.initState();
    _loadLoyaltySettings();
  }

  @override
  void dispose() {
    _percentageController.dispose();
    _maxCashbackController.dispose();
    _minOrderController.dispose();
    _minOrdersCountController.dispose();
    super.dispose();
  }

  void _showInternalMessage(String msg, {bool isError = false}) {
    if (!mounted) return;
    setState(() {
      internalMessage = msg;
      isInternalError = isError;
    });
    Future.delayed(const Duration(seconds: 3), () {
      if (mounted) setState(() => internalMessage = null);
    });
  }

  Future<void> _loadLoyaltySettings() async {
    try {
      final doc = await FirebaseFirestore.instance
          .collection('settings')
          .doc('loyalty_settings')
          .get();
      if (doc.exists && doc.data() != null) {
        final data = doc.data()!;
        setState(() {
          isCashbackEnabled = data['isCashbackEnabled'] ?? true;
          _percentageController.text =
              (data['cashbackPercentage'] ?? 3).toString();
          _maxCashbackController.text =
              (data['maxCashbackPerOrder'] ?? 150).toString();
          _minOrderController.text =
              (data['minOrderForCashback'] ?? 500).toString();
          _minOrdersCountController.text =
              (data['minCompletedOrdersRequired'] ?? 0).toString();
        });
      }
    } catch (_) {
    } finally {
      if (mounted) setState(() => isLoading = false);
    }
  }

  Future<void> _saveLoyaltySettings() async {
    final bool isArabic = context.isArabicRead;
    setState(() => isSaving = true);
    try {
      await FirebaseFirestore.instance
          .collection('settings')
          .doc('loyalty_settings')
          .set({
        'isCashbackEnabled': isCashbackEnabled,
        'cashbackPercentage':
        double.tryParse(_percentageController.text.trim()) ?? 3.0,
        'maxCashbackPerOrder':
        double.tryParse(_maxCashbackController.text.trim()) ?? 150.0,
        'minOrderForCashback':
        double.tryParse(_minOrderController.text.trim()) ?? 500.0,
        'minCompletedOrdersRequired':
        int.tryParse(_minOrdersCountController.text.trim()) ?? 0,
        'updatedAt': FieldValue.serverTimestamp(),
      }, SetOptions(merge: true));

      if (!mounted) return;
      _showInternalMessage(
        isArabic
            ? 'تم حفظ إعدادات كاش باك الأمانة بنجاح 💎'
            : 'Honest CashBack settings saved successfully 💎',
      );
      await Future.delayed(const Duration(milliseconds: 1100));
      if (!mounted) return;
      Navigator.pop(context);
    } catch (e) {
      if (!mounted) return;
      _showInternalMessage(
        isArabic ? 'خطأ أثناء الحفظ: $e' : 'Error while saving: $e',
        isError: true,
      );
    } finally {
      if (mounted) setState(() => isSaving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    const Color primaryNavy = Color(0xFF0D1B2A);
    const Color brandOrange = Color(0xFFFF9F0A);

    return Directionality(
      textDirection: context.appDirection,
      child: Container(
        padding: EdgeInsets.only(
          bottom: MediaQuery.of(context).viewInsets.bottom + 16,
          top: 16,
          left: 20,
          right: 20,
        ),
        decoration: const BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
        ),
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
            const SizedBox(height: 16),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Row(
                  children: [
                    const Icon(
                      Icons.verified_rounded,
                      color: Colors.green,
                      size: 26,
                    ),
                    const SizedBox(width: 8),
                    Text(
                      context.tr(
                        'إعدادات كاش باك الأمانة',
                        'Honest CashBack Settings',
                      ),
                      style: const TextStyle(
                        fontFamily: 'Cairo',
                        fontSize: 17,
                        fontWeight: FontWeight.bold,
                        color: primaryNavy,
                      ),
                    ),
                  ],
                ),
                InkWell(
                  onTap: () => Navigator.pop(context),
                  child: Container(
                    height: 32,
                    width: 32,
                    decoration: BoxDecoration(
                      color: Colors.white,
                      borderRadius: BorderRadius.circular(8),
                      border: Border.all(color: Colors.black, width: 2),
                    ),
                    child:
                    const Icon(Icons.close, color: Colors.black, size: 20),
                  ),
                ),
              ],
            ),
            const Divider(height: 24),
            if (internalMessage != null)
              Container(
                margin: const EdgeInsets.only(bottom: 12),
                padding:
                const EdgeInsets.symmetric(vertical: 10, horizontal: 14),
                decoration: BoxDecoration(
                  color: isInternalError
                      ? Colors.red.shade50
                      : Colors.green.shade50,
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(
                    color: isInternalError
                        ? Colors.red.shade300
                        : Colors.green.shade400,
                  ),
                ),
                child: Text(
                  internalMessage!,
                  style: TextStyle(
                    fontFamily: 'Cairo',
                    fontWeight: FontWeight.bold,
                    fontSize: 13,
                    color: isInternalError
                        ? Colors.red.shade800
                        : Colors.green.shade800,
                  ),
                ),
              ),
            if (isLoading)
              const Padding(
                padding: EdgeInsets.symmetric(vertical: 40),
                child: Center(
                  child: CircularProgressIndicator(color: brandOrange),
                ),
              )
            else
              Flexible(
                child: SingleChildScrollView(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Container(
                        decoration: BoxDecoration(
                          color: isCashbackEnabled
                              ? Colors.green.shade50
                              : Colors.red.shade50,
                          borderRadius: BorderRadius.circular(14),
                          border: Border.all(
                            color: isCashbackEnabled
                                ? Colors.green.shade400
                                : Colors.red.shade300,
                            width: 1.5,
                          ),
                        ),
                        child: SwitchListTile(
                          title: Text(
                            context.tr(
                              'تفعيل نظام كاش باك الأمانة',
                              'Enable Honest CashBack',
                            ),
                            style: const TextStyle(
                              fontFamily: 'Cairo',
                              fontWeight: FontWeight.bold,
                              fontSize: 15,
                            ),
                          ),
                          subtitle: Text(
                            isCashbackEnabled
                                ? context.tr(
                              'يُضاف الرصيد تلقائياً للعميل عند تسليم الطلب',
                              'Credit is added automatically upon order delivery',
                            )
                                : context.tr(
                              'النظام متوقف حالياً',
                              'System is currently paused',
                            ),
                            style: TextStyle(
                              fontFamily: 'Cairo',
                              fontSize: 12,
                              color: isCashbackEnabled
                                  ? Colors.green.shade700
                                  : Colors.red.shade700,
                            ),
                          ),
                          value: isCashbackEnabled,
                          activeThumbColor: Colors.green,
                          onChanged: (val) =>
                              setState(() => isCashbackEnabled = val),
                        ),
                      ),
                      const SizedBox(height: 16),
                      Row(
                        children: [
                          Expanded(
                            child: TextFormField(
                              controller: _percentageController,
                              keyboardType:
                              const TextInputType.numberWithOptions(
                                decimal: true,
                              ),
                              decoration: InputDecoration(
                                labelText: context.tr(
                                  'نسبة الكاش باك (%)',
                                  'CashBack Rate (%)',
                                ),
                                labelStyle: const TextStyle(
                                  fontFamily: 'Cairo',
                                  fontSize: 12,
                                ),
                                border: OutlineInputBorder(
                                  borderRadius: BorderRadius.circular(12),
                                ),
                              ),
                            ),
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: TextFormField(
                              controller: _maxCashbackController,
                              keyboardType: TextInputType.number,
                              decoration: InputDecoration(
                                labelText: context.tr(
                                  'الحد الأقصى للطلب (ج.م)',
                                  'Max per Order (EGP)',
                                ),
                                labelStyle: const TextStyle(
                                  fontFamily: 'Cairo',
                                  fontSize: 12,
                                ),
                                border: OutlineInputBorder(
                                  borderRadius: BorderRadius.circular(12),
                                ),
                              ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 14),
                      Row(
                        children: [
                          Expanded(
                            child: TextFormField(
                              controller: _minOrderController,
                              keyboardType: TextInputType.number,
                              decoration: InputDecoration(
                                labelText: context.tr(
                                  'الحد الأدنى للطلب (ج.م)',
                                  'Min Order (EGP)',
                                ),
                                labelStyle: const TextStyle(
                                  fontFamily: 'Cairo',
                                  fontSize: 12,
                                ),
                                border: OutlineInputBorder(
                                  borderRadius: BorderRadius.circular(12),
                                ),
                              ),
                            ),
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: TextFormField(
                              controller: _minOrdersCountController,
                              keyboardType: TextInputType.number,
                              decoration: InputDecoration(
                                labelText: context.tr(
                                  'طلبات سابقة مطلوبة',
                                  'Required Past Orders',
                                ),
                                labelStyle: const TextStyle(
                                  fontFamily: 'Cairo',
                                  fontSize: 12,
                                ),
                                border: OutlineInputBorder(
                                  borderRadius: BorderRadius.circular(12),
                                ),
                              ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 20),
                      ElevatedButton(
                        style: ElevatedButton.styleFrom(
                          backgroundColor: brandOrange,
                          padding: const EdgeInsets.symmetric(vertical: 14),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(12),
                          ),
                        ),
                        onPressed: isSaving ? null : _saveLoyaltySettings,
                        child: isSaving
                            ? const SizedBox(
                          width: 22,
                          height: 22,
                          child: CircularProgressIndicator(
                            color: Colors.white,
                            strokeWidth: 2,
                          ),
                        )
                            : Text(
                          context.tr(
                            'حفظ إعدادات الكاش باك 🚀',
                            'Save CashBack Settings 🚀',
                          ),
                          style: const TextStyle(
                            fontFamily: 'Cairo',
                            fontWeight: FontWeight.bold,
                            fontSize: 15,
                            color: Colors.white,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

// ============================================================================
// الهيدر الديناميكي الاحترافي
// ============================================================================
class AdminDynamicHeader extends StatefulWidget {
  final String? profileImageUrl;
  final VoidCallback onUpdateProfileImage;
  final VoidCallback onResetTestData;
  final void Function(List lowStockItems) onShowLowStock;
  final VoidCallback onShowSystemSettings;
  final void Function(String message, {bool isError}) onShowSnackBar;

  const AdminDynamicHeader({
    super.key,
    required this.profileImageUrl,
    required this.onUpdateProfileImage,
    required this.onResetTestData,
    required this.onShowLowStock,
    required this.onShowSystemSettings,
    required this.onShowSnackBar,
  });

  @override
  State<AdminDynamicHeader> createState() => _AdminDynamicHeaderState();
}

class _AdminDynamicHeaderState extends State<AdminDynamicHeader> {
  static const Color _primaryNavy = Color(0xFF0D1B2A);
  static const Color _accentGold = Color(0xFFFFD166);
  static const Color _darkCapsule = Color(0xFF091322);
  static const String _defaultHeaderAsset =
      'assets/images/control_room_header.png';

  String? _headerImageUrl;
  File? _localHeaderPreview;
  bool _isUploadingHeader = false;

  @override
  void initState() {
    super.initState();
    _loadHeaderImage();
  }

  Future<void> _loadHeaderImage() async {
    try {
      final doc = await FirebaseFirestore.instance
          .collection('settings')
          .doc('dashboard_branding')
          .get();
      if (!mounted) return;
      final url = doc.data()?['headerImageUrl'] as String?;
      if (url != null && url.isNotEmpty) setState(() => _headerImageUrl = url);
    } catch (e) {
      debugPrint('Error loading header image: $e');
    }
  }

  Future<void> _updateHeaderImage() async {
    if (_isUploadingHeader) return;
    final pickedFile = await ImagePicker().pickImage(
      source: ImageSource.gallery,
      maxWidth: 1200,
      imageQuality: 75,
    );
    if (pickedFile == null || !mounted) return;

    final File selectedFile = File(pickedFile.path);
    setState(() => _isUploadingHeader = true);
    showDialog(
      context: context,
      barrierDismissible: false,
      builder: (_) => const Center(
        child: CircularProgressIndicator(color: _accentGold),
      ),
    );

    try {
      const String fileName = 'branding/dashboard_header.jpg';
      final TaskSnapshot snap =
      await FirebaseStorage.instance.ref(fileName).putFile(selectedFile);
      final String downloadUrl = await snap.ref.getDownloadURL();
      await FirebaseFirestore.instance
          .collection('settings')
          .doc('dashboard_branding')
          .set({
        'headerImageUrl': downloadUrl,
        'updatedAt': FieldValue.serverTimestamp(),
      }, SetOptions(merge: true));

      if (!mounted) return;
      setState(() {
        _localHeaderPreview = selectedFile;
        _headerImageUrl = downloadUrl;
      });
      Navigator.of(context, rootNavigator: true).pop();
      widget.onShowSnackBar(
        context.trRead(
          'تم تحديث صورة الهيدر بنجاح',
          'Header image updated successfully',
        ),
      );
    } catch (e) {
      if (!mounted) return;
      Navigator.of(context, rootNavigator: true).pop();
      widget.onShowSnackBar(
        context.trRead(
          'تعذر رفع صورة الهيدر، حاول مرة أخرى',
          'Failed to upload header image, please try again',
        ),
        isError: true,
      );
    } finally {
      if (mounted) setState(() => _isUploadingHeader = false);
    }
  }

  Widget _buildHeaderBackground() {
    if (_localHeaderPreview != null) {
      return Image.file(
        _localHeaderPreview!,
        fit: BoxFit.cover,
        alignment: Alignment.topCenter,
      );
    }
    if (_headerImageUrl != null && _headerImageUrl!.isNotEmpty) {
      return Image.network(
        _headerImageUrl!,
        fit: BoxFit.cover,
        alignment: Alignment.topCenter,
        loadingBuilder: (context, child, loadingProgress) =>
        loadingProgress == null
            ? child
            : Image.asset(
          _defaultHeaderAsset,
          fit: BoxFit.cover,
          alignment: Alignment.topCenter,
        ),
        errorBuilder: (_, __, ___) => Image.asset(
          _defaultHeaderAsset,
          fit: BoxFit.cover,
          alignment: Alignment.topCenter,
        ),
      );
    }
    return Image.asset(
      _defaultHeaderAsset,
      fit: BoxFit.cover,
      alignment: Alignment.topCenter,
    );
  }

  Widget _buildIconButton({
    required IconData icon,
    required VoidCallback onTap,
    required String tooltip,
    Widget? badge,
  }) {
    return Tooltip(
      message: tooltip,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(22),
        child: Stack(
          clipBehavior: Clip.none,
          alignment: Alignment.topRight,
          children: [
            Container(
              padding: const EdgeInsets.all(8.5),
              decoration: BoxDecoration(
                color: _darkCapsule.withAlpha(235),
                shape: BoxShape.circle,
                border: Border.all(
                  color: _accentGold.withAlpha(230),
                  width: 1.4,
                ),
                boxShadow: [
                  BoxShadow(
                    color: Colors.black.withAlpha(140),
                    blurRadius: 8,
                    offset: const Offset(0, 2),
                  ),
                ],
              ),
              child: Icon(icon, color: _accentGold, size: 19),
            ),
            if (badge != null) Positioned(top: -5, right: -5, child: badge),
          ],
        ),
      ),
    );
  }

  Widget _buildResetItemRow(IconData icon, String text, Color color) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 6),
      child: Row(
        children: [
          Icon(icon, color: color, size: 18),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              text,
              style: TextStyle(
                fontFamily: 'Cairo',
                fontSize: 13,
                color: Colors.grey.shade800,
              ),
            ),
          ),
        ],
      ),
    );
  }

  void _showResetDialog() {
    final bool isArabic = context.isArabicRead;
    HapticFeedback.heavyImpact();
    showDialog(
      context: context,
      builder: (ctx) => Directionality(
        textDirection: isArabic ? TextDirection.rtl : TextDirection.ltr,
        child: Dialog(
          shape:
          RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
          elevation: 10,
          child: Padding(
            padding: const EdgeInsets.all(24.0),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Container(
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                        color: Colors.deepPurple.withAlpha(25),
                        shape: BoxShape.circle,
                      ),
                      child: const Icon(
                        Icons.settings_backup_restore_rounded,
                        color: Colors.deepPurpleAccent,
                        size: 32,
                      ),
                    ),
                    const SizedBox(width: 16),
                    Expanded(
                      child: Text(
                        isArabic
                            ? 'إعادة تهيئة بيئة الاختبار'
                            : 'Reset Test Environment',
                        style: const TextStyle(
                          fontFamily: 'Cairo',
                          fontWeight: FontWeight.bold,
                          fontSize: 18,
                        ),
                      ),
                    ),
                  ],
                ),
                const Padding(
                  padding: EdgeInsets.symmetric(vertical: 16),
                  child: Divider(thickness: 1, height: 1),
                ),
                Text(
                  isArabic
                      ? 'سيتم تنفيذ الإجراءات التالية لتهيئة النظام:'
                      : 'The following actions will be executed to reset the system:',
                  style: const TextStyle(
                    fontFamily: 'Cairo',
                    fontWeight: FontWeight.bold,
                    fontSize: 14,
                    color: Colors.black87,
                  ),
                ),
                const SizedBox(height: 12),
                _buildResetItemRow(
                  Icons.cleaning_services_rounded,
                  isArabic
                      ? 'تصفير (الطلبات، المرتجعات، الخزينة).'
                      : 'Clear (Orders, Returns, Treasury).',
                  Colors.redAccent,
                ),
                _buildResetItemRow(
                  Icons.inventory_rounded,
                  isArabic
                      ? 'استعادة المخزون من فواتير الشراء الأساسية.'
                      : 'Restore stock from purchase invoices.',
                  Colors.green,
                ),
                const SizedBox(height: 24),
                Row(
                  children: [
                    Expanded(
                      child: TextButton(
                        onPressed: () => Navigator.pop(ctx),
                        child: Text(
                          isArabic ? 'إلغاء وتراجع' : 'Cancel',
                          style: const TextStyle(
                            fontFamily: 'Cairo',
                            color: Colors.grey,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      flex: 2,
                      child: ElevatedButton(
                        style: ElevatedButton.styleFrom(
                          backgroundColor: Colors.deepPurpleAccent,
                          padding: const EdgeInsets.symmetric(vertical: 12),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(10),
                          ),
                        ),
                        onPressed: () {
                          Navigator.pop(ctx);
                          widget.onResetTestData();
                        },
                        child: Text(
                          isArabic ? 'بدء التهيئة' : 'Start Reset',
                          style: const TextStyle(
                            color: Colors.white,
                            fontFamily: 'Cairo',
                            fontWeight: FontWeight.bold,
                            fontSize: 14,
                          ),
                        ),
                      ),
                    ),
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
    final double statusBarHeight = MediaQuery.of(context).padding.top;
    final bool hasProfileImage =
        widget.profileImageUrl != null && widget.profileImageUrl!.isNotEmpty;

    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: const SystemUiOverlayStyle(
        statusBarColor: _primaryNavy,
        statusBarIconBrightness: Brightness.light,
        statusBarBrightness: Brightness.dark,
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            height: statusBarHeight,
            width: double.infinity,
            color: _primaryNavy,
          ),
          Container(
            width: double.infinity,
            height: 165,
            decoration: BoxDecoration(
              color: _primaryNavy,
              borderRadius: const BorderRadius.only(
                bottomLeft: Radius.circular(30),
                bottomRight: Radius.circular(30),
              ),
              boxShadow: [
                BoxShadow(
                  color: _primaryNavy.withAlpha(55),
                  blurRadius: 12,
                  offset: const Offset(0, 4),
                ),
              ],
            ),
            child: ClipRRect(
              borderRadius: const BorderRadius.only(
                bottomLeft: Radius.circular(30),
                bottomRight: Radius.circular(30),
              ),
              child: Stack(
                fit: StackFit.expand,
                children: [
                  _buildHeaderBackground(),
                  Container(
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        begin: Alignment.topCenter,
                        end: Alignment.bottomCenter,
                        colors: [
                          Colors.transparent,
                          Colors.transparent,
                          _primaryNavy.withAlpha(175),
                        ],
                        stops: const [0.0, 0.55, 1.0],
                      ),
                    ),
                  ),
                  Align(
                    alignment: Alignment.bottomCenter,
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(12, 0, 12, 12),
                      child: Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        crossAxisAlignment: CrossAxisAlignment.center,
                        children: [
                          Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              GestureDetector(
                                onTap: widget.onUpdateProfileImage,
                                child: Stack(
                                  alignment: Alignment.bottomRight,
                                  children: [
                                    Container(
                                      padding: const EdgeInsets.all(2),
                                      decoration: const BoxDecoration(
                                        color: _accentGold,
                                        shape: BoxShape.circle,
                                      ),
                                      child: CircleAvatar(
                                        radius: 22,
                                        backgroundColor: Colors.white,
                                        backgroundImage: hasProfileImage
                                            ? NetworkImage(
                                          widget.profileImageUrl!,
                                        )
                                            : null,
                                        child: !hasProfileImage
                                            ? const Icon(
                                          Icons.person,
                                          size: 26,
                                          color: _primaryNavy,
                                        )
                                            : null,
                                      ),
                                    ),
                                    Container(
                                      padding: const EdgeInsets.all(3),
                                      decoration: BoxDecoration(
                                        color: _accentGold,
                                        shape: BoxShape.circle,
                                        border: Border.all(
                                          color: _primaryNavy,
                                          width: 1.8,
                                        ),
                                      ),
                                      child: const Icon(
                                        Icons.camera_alt,
                                        size: 10,
                                        color: _primaryNavy,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                              const SizedBox(width: 8),
                              _buildIconButton(
                                icon: Icons.wallpaper_rounded,
                                tooltip: context.tr(
                                  'تغيير صورة الهيدر',
                                  'Change Header Image',
                                ),
                                onTap: () {
                                  HapticFeedback.selectionClick();
                                  _updateHeaderImage();
                                },
                              ),
                              const SizedBox(width: 6),
                              _buildIconButton(
                                icon: Icons.restart_alt_rounded,
                                tooltip: context.tr(
                                  'إعادة تهيئة بيئة الاختبار',
                                  'Reset Test Environment',
                                ),
                                onTap: _showResetDialog,
                              ),
                            ],
                          ),
                          Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              StreamBuilder<QuerySnapshot>(
                                stream: FirebaseFirestore.instance
                                    .collection('products')
                                    .snapshots(),
                                builder: (context, snapshot) {
                                  int lowStockCount = 0;
                                  final List lowStockList = [];
                                  for (var doc in snapshot.data?.docs ?? []) {
                                    final data =
                                    doc.data() as Map<String, dynamic>;
                                    final double price = double.tryParse(
                                      data['price'].toString(),
                                    ) ??
                                        0;
                                    final int stock = int.tryParse(
                                      data['stockQuantity'].toString(),
                                    ) ??
                                        0;
                                    if (stock <= (price >= 1500 ? 2 : 5)) {
                                      lowStockCount++;
                                      lowStockList.add(data);
                                    }
                                  }

                                  return _buildIconButton(
                                    icon: Icons.notifications_active_rounded,
                                    tooltip: context.tr(
                                      'تنبيهات نواقص المخزون',
                                      'Low Stock Alerts',
                                    ),
                                    onTap: () {
                                      HapticFeedback.selectionClick();
                                      if (lowStockCount > 0) {
                                        widget.onShowLowStock(lowStockList);
                                      } else {
                                        widget.onShowSnackBar(
                                          context.trRead(
                                            'المخزون آمن، لا توجد نواقص',
                                            'Stock is safe, no low items',
                                          ),
                                        );
                                      }
                                    },
                                    badge: lowStockCount > 0
                                        ? Container(
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 5,
                                        vertical: 2,
                                      ),
                                      decoration: BoxDecoration(
                                        color: Colors.red.shade600,
                                        borderRadius:
                                        BorderRadius.circular(10),
                                        border: Border.all(
                                          color: Colors.white,
                                          width: 1.2,
                                        ),
                                      ),
                                      child: Text(
                                        context.fmtNum(lowStockCount),
                                        style: const TextStyle(
                                          fontSize: 10,
                                          fontWeight: FontWeight.bold,
                                          color: Colors.white,
                                          height: 1.1,
                                        ),
                                      ),
                                    )
                                        : null,
                                  );
                                },
                              ),
                              const SizedBox(width: 6),
                              _buildIconButton(
                                icon: Icons.settings_rounded,
                                tooltip: context.tr(
                                  'إعدادات النظام',
                                  'System Settings',
                                ),
                                onTap: () {
                                  HapticFeedback.lightImpact();
                                  widget.onShowSystemSettings();
                                },
                              ),
                              const SizedBox(width: 6),
                              _buildIconButton(
                                icon: Icons.logout_rounded,
                                tooltip: context.tr('تسجيل الخروج', 'Sign Out'),
                                onTap: () async {
                                  HapticFeedback.lightImpact();
                                  await FirebaseAuth.instance.signOut();
                                  if (context.mounted) context.go(Routes.login);
                                },
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}
