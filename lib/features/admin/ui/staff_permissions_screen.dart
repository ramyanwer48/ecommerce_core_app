import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';

import '../../../core/di/dependency_injection.dart';
import '../../../core/localization/locale_cubit.dart';
import '../logic/admin_orders_cubit.dart';

// استدعاءات الشاشات والنوافذ الموجودة في لوحة التحكم
import 'admin_dashboard_screen.dart';
import 'manage_returns_screen.dart';
import 'manual_purchase_screen.dart';
import 'purchases_history_screen.dart';
import 'pos_screen.dart';
import 'admin_orders_screen.dart';
import 'sales_invoices_screen.dart';
import 'manage_products_screen.dart';
import 'manage_categories_screen.dart';
import 'inventory_audit_screen.dart';
import 'storekeeper_audit_screen.dart';
import 'shipping_companies_screen.dart';
import 'waybills_screen.dart';
import 'treasury_screen.dart';
import 'admin_banner_screen.dart';
import 'admin_coupons_screen.dart';
import 'app_update_admin_screen.dart';
import 'widgets/naaseh_control_sheet.dart';
import '../../purchases/ui/ai_purchase_screen.dart';
import '../../partners/ui/supplier_screen.dart';
import '../../partners/ui/customers_screen.dart';
import '../../partners/ui/partners_management_screen.dart';

typedef _ScreenList = List<StaffScreenItem>;

/// تعريف موحد لكل كارت صلاحية في النظام
class StaffScreenItem {
  final String key;
  final String sectionTitle;
  final String sectionTitleEn;
  final IconData sectionIcon;
  final String title;
  final String titleEn;
  final String subtitle;
  final String subtitleEn;
  final IconData icon;
  final Color color;
  final void Function(BuildContext context) onTap;

  const StaffScreenItem({
    required this.key,
    required this.sectionTitle,
    required this.sectionTitleEn,
    required this.sectionIcon,
    required this.title,
    required this.titleEn,
    required this.subtitle,
    required this.subtitleEn,
    required this.icon,
    required this.color,
    required this.onTap,
  });

  String getSectionTitle(bool isArabic) => isArabic ? sectionTitle : sectionTitleEn;
  String getTitle(bool isArabic) => isArabic ? title : titleEn;
  String getSubtitle(bool isArabic) => isArabic ? subtitle : subtitleEn;
}

/// السجل المركزي لجميع كروت لوحة التحكم
/// ملاحظة: أي كارت جديد تضيفه هنا هيظهر أوتوماتيك في شاشة اختيار الصلاحيات وفي شاشة "صلاحياتي" للموظف
class StaffPermissionsRegistry {
  static final List<StaffScreenItem> allScreens = [
    // 1. المرتجعات والاسترداد
    StaffScreenItem(
      key: 'manageReturns',
      sectionTitle: 'المرتجعات والاسترداد',
      sectionTitleEn: 'Returns & Refunds',
      sectionIcon: Icons.assignment_return_rounded,
      title: 'إدارة المرتجعات',
      titleEn: 'Manage Returns',
      subtitle: 'مراجعة واعتماد المرتجعات',
      subtitleEn: 'Review & approve returns',
      icon: Icons.assignment_return_rounded,
      color: Colors.orange.shade800,
      onTap: (context) => Navigator.push(
        context,
        MaterialPageRoute(builder: (_) => const ManageReturnsScreen()),
      ),
    ),

    // 2. إدارة المشتريات والموردين
    StaffScreenItem(
      key: 'aiPurchase',
      sectionTitle: 'إدارة المشتريات والموردين',
      sectionTitleEn: 'Purchases & Suppliers',
      sectionIcon: Icons.shopping_cart_checkout_rounded,
      title: 'فاتورة مشتريات ✨',
      titleEn: 'Purchase Invoice ✨',
      subtitle: 'إدخال بالذكاء الاصطناعي',
      subtitleEn: 'AI-powered entry',
      icon: Icons.document_scanner_rounded,
      color: Colors.deepPurple,
      onTap: (context) => Navigator.push(
        context,
        MaterialPageRoute(builder: (_) => const AiPurchaseScreen()),
      ),
    ),
    StaffScreenItem(
      key: 'manualPurchase',
      sectionTitle: 'إدارة المشتريات والموردين',
      sectionTitleEn: 'Purchases & Suppliers',
      sectionIcon: Icons.shopping_cart_checkout_rounded,
      title: 'فاتورة مشتريات (يدوي)',
      titleEn: 'Purchase Invoice (Manual)',
      subtitle: 'إدخال يدوي',
      subtitleEn: 'Manual entry',
      icon: Icons.edit_document,
      color: Colors.blue.shade700,
      onTap: (context) => Navigator.push(
        context,
        MaterialPageRoute(builder: (_) => const ManualPurchaseScreen()),
      ),
    ),
    StaffScreenItem(
      key: 'purchasesHistory',
      sectionTitle: 'إدارة المشتريات والموردين',
      sectionTitleEn: 'Purchases & Suppliers',
      sectionIcon: Icons.shopping_cart_checkout_rounded,
      title: 'سجل المشتريات',
      titleEn: 'Purchases History',
      subtitle: 'فواتير شراء البضاعة',
      subtitleEn: 'Stock purchase invoices',
      icon: Icons.history_rounded,
      color: Colors.indigo,
      onTap: (context) => Navigator.push(
        context,
        MaterialPageRoute(builder: (_) => const PurchasesHistoryScreen()),
      ),
    ),
    StaffScreenItem(
      key: 'partners',
      sectionTitle: 'إدارة المشتريات والموردين',
      sectionTitleEn: 'Purchases & Suppliers',
      sectionIcon: Icons.shopping_cart_checkout_rounded,
      title: 'حسابات الموردين',
      titleEn: 'Supplier Accounts',
      subtitle: 'أرصدة ومديونيات',
      subtitleEn: 'Balances & payables',
      icon: Icons.store_mall_directory_rounded,
      color: Colors.brown.shade600,
      onTap: (context) => Navigator.push(
        context,
        MaterialPageRoute(builder: (_) => const SupplierScreen()),
      ),
    ),

    // 3. المبيعات والعملاء
    StaffScreenItem(
      key: 'pos',
      sectionTitle: 'المبيعات والعملاء',
      sectionTitleEn: 'Sales & Customers',
      sectionIcon: Icons.point_of_sale_rounded,
      title: 'المبيعات المباشرة',
      titleEn: 'Direct Sales (POS)',
      subtitle: 'مبيعات المقر/الكاشير',
      subtitleEn: 'In-store / Cashier sales',
      icon: Icons.storefront_rounded,
      color: Colors.green.shade600,
      onTap: (context) => Navigator.push(
        context,
        MaterialPageRoute(builder: (_) => const PosScreen()),
      ),
    ),
    StaffScreenItem(
      key: 'adminOrders',
      sectionTitle: 'المبيعات والعملاء',
      sectionTitleEn: 'Sales & Customers',
      sectionIcon: Icons.point_of_sale_rounded,
      title: 'طلبات المتجر',
      titleEn: 'Store Orders',
      subtitle: 'أوردرات الأونلاين',
      subtitleEn: 'Online orders',
      icon: Icons.language_rounded,
      color: Colors.orange.shade700,
      onTap: (context) => Navigator.push(
        context,
        MaterialPageRoute(
          builder: (_) => BlocProvider(
            create: (context) => getIt<AdminOrdersCubit>()..fetchAllOrders(),
            child: const AdminOrdersScreen(),
          ),
        ),
      ),
    ),
    StaffScreenItem(
      key: 'salesInvoices',
      sectionTitle: 'المبيعات والعملاء',
      sectionTitleEn: 'Sales & Customers',
      sectionIcon: Icons.point_of_sale_rounded,
      title: 'فواتير المبيعات',
      titleEn: 'Sales Invoices',
      subtitle: 'السجل المجمع (المقر والأونلاين)',
      subtitleEn: 'Consolidated log (POS & Online)',
      icon: Icons.receipt_long_rounded,
      color: Colors.teal.shade600,
      onTap: (context) => Navigator.push(
        context,
        MaterialPageRoute(builder: (_) => const SalesInvoicesScreen()),
      ),
    ),
    StaffScreenItem(
      key: 'customers',
      sectionTitle: 'المبيعات والعملاء',
      sectionTitleEn: 'Sales & Customers',
      sectionIcon: Icons.point_of_sale_rounded,
      title: 'حسابات العملاء',
      titleEn: 'Customer Accounts',
      subtitle: 'المدينون وأرصدتهم',
      subtitleEn: 'Receivables & balances',
      icon: Icons.groups_rounded,
      color: Colors.blueGrey,
      onTap: (context) => Navigator.push(
        context,
        MaterialPageRoute(builder: (_) => const CustomersScreen()),
      ),
    ),

    // 4. المخزن والمنتجات
    StaffScreenItem(
      key: 'manageProducts',
      sectionTitle: 'المخزن والمنتجات',
      sectionTitleEn: 'Inventory & Products',
      sectionIcon: Icons.inventory_2_rounded,
      title: 'إدارة المنتجات',
      titleEn: 'Manage Products',
      subtitle: 'إضافة وتسعير',
      subtitleEn: 'Add & price items',
      icon: Icons.format_list_bulleted_rounded,
      color: Colors.amber.shade700,
      onTap: (context) => Navigator.push(
        context,
        MaterialPageRoute(builder: (_) => const ManageProductsScreen()),
      ),
    ),
    StaffScreenItem(
      key: 'manageCategories',
      sectionTitle: 'المخزن والمنتجات',
      sectionTitleEn: 'Inventory & Products',
      sectionIcon: Icons.inventory_2_rounded,
      title: 'التصنيفات والأقسام',
      titleEn: 'Categories',
      subtitle: 'إدارة الهيكلة',
      subtitleEn: 'Manage structure',
      icon: Icons.category_rounded,
      color: Colors.purple.shade600,
      onTap: (context) => Navigator.push(
        context,
        MaterialPageRoute(builder: (_) => const ManageCategoriesScreen()),
      ),
    ),
    StaffScreenItem(
      key: 'inventoryAudit',
      sectionTitle: 'المخزن والمنتجات',
      sectionTitleEn: 'Inventory & Products',
      sectionIcon: Icons.inventory_2_rounded,
      title: 'إدارة الجرد',
      titleEn: 'Inventory Audit',
      subtitle: 'اعتمادات وتوالف',
      subtitleEn: 'Approvals & damages',
      icon: Icons.fact_check_rounded,
      color: Colors.grey.shade800,
      onTap: (context) => Navigator.push(
        context,
        MaterialPageRoute(builder: (_) => const InventoryAuditScreen()),
      ),
    ),
    StaffScreenItem(
      key: 'storekeeperAudit',
      sectionTitle: 'المخزن والمنتجات',
      sectionTitleEn: 'Inventory & Products',
      sectionIcon: Icons.inventory_2_rounded,
      title: 'جرد فعلي',
      titleEn: 'Physical Count',
      subtitle: 'جرد الموظف 👁️',
      subtitleEn: 'Staff count 👁️',
      icon: Icons.qr_code_scanner,
      color: Colors.pink.shade400,
      onTap: (context) => Navigator.push(
        context,
        MaterialPageRoute(builder: (_) => const StorekeeperAuditScreen()),
      ),
    ),

    // 5. إدارة الشحن والتوصيل
    StaffScreenItem(
      key: 'shippingCompanies',
      sectionTitle: 'إدارة الشحن والتوصيل',
      sectionTitleEn: 'Shipping & Delivery',
      sectionIcon: Icons.local_shipping_rounded,
      title: 'شركات الشحن',
      titleEn: 'Shipping Companies',
      subtitle: 'حسابات ومستحقات',
      subtitleEn: 'Accounts & dues',
      icon: Icons.directions_car_rounded,
      color: Colors.lightBlue.shade700,
      onTap: (context) => Navigator.push(
        context,
        MaterialPageRoute(builder: (_) => const ShippingCompaniesScreen()),
      ),
    ),
    StaffScreenItem(
      key: 'waybills',
      sectionTitle: 'إدارة الشحن والتوصيل',
      sectionTitleEn: 'Shipping & Delivery',
      sectionIcon: Icons.local_shipping_rounded,
      title: 'بوالص الشحن',
      titleEn: 'Waybills',
      subtitle: 'إسناد وطباعة البوليصة',
      subtitleEn: 'Assign & print waybills',
      icon: Icons.receipt_long_rounded,
      color: Colors.deepPurple.shade600,
      onTap: (context) => Navigator.push(
        context,
        MaterialPageRoute(builder: (_) => const WaybillsScreen()),
      ),
    ),

    // 6. الخزينة والماليات والشركاء
    StaffScreenItem(
      key: 'treasury',
      sectionTitle: 'الخزينة والماليات والشركاء',
      sectionTitleEn: 'Treasury, Finance & Partners',
      sectionIcon: Icons.account_balance_rounded,
      title: 'المركز المالي',
      titleEn: 'Financial Center',
      subtitle: 'الخزينة والأرباح',
      subtitleEn: 'Treasury & profits',
      icon: Icons.account_balance_wallet_rounded,
      color: Colors.green.shade800,
      onTap: (context) => Navigator.push(
        context,
        MaterialPageRoute(builder: (_) => const TreasuryScreen()),
      ),
    ),
    StaffScreenItem(
      key: 'shareholders',
      sectionTitle: 'الخزينة والماليات والشركاء',
      sectionTitleEn: 'Treasury, Finance & Partners',
      sectionIcon: Icons.account_balance_rounded,
      title: 'إدارة الشركاء والأرباح',
      titleEn: 'Partners & Profits',
      subtitle: 'رأس المال والنسب والتشغيل',
      subtitleEn: 'Capital, shares & operations',
      icon: Icons.handshake_rounded,
      color: const Color(0xFF0D1B2A),
      onTap: (context) => Navigator.push(
        context,
        MaterialPageRoute(builder: (_) => const PartnersManagementScreen()),
      ),
    ),

    // 7. واجهة المتجر والعروض
    StaffScreenItem(
      key: 'adminBanner',
      sectionTitle: 'واجهة المتجر والعروض',
      sectionTitleEn: 'Storefront & Offers',
      sectionIcon: Icons.storefront_rounded,
      title: 'الإعلانات والبانرات',
      titleEn: 'Ads & Banners',
      subtitle: 'واجهة التطبيق',
      subtitleEn: 'App storefront',
      icon: Icons.view_carousel_rounded,
      color: Colors.pink.shade500,
      onTap: (context) => Navigator.push(
        context,
        MaterialPageRoute(builder: (_) => const AdminBannerScreen()),
      ),
    ),
    StaffScreenItem(
      key: 'manageCoupons',
      sectionTitle: 'واجهة المتجر والعروض',
      sectionTitleEn: 'Storefront & Offers',
      sectionIcon: Icons.storefront_rounded,
      title: 'كوبونات الخصم',
      titleEn: 'Promo Coupons',
      subtitle: 'إدارة التخفيضات',
      subtitleEn: 'Manage discounts',
      icon: Icons.local_offer_rounded,
      color: Colors.redAccent,
      onTap: (context) => Navigator.push(
        context,
        MaterialPageRoute(builder: (_) => const AdminCouponsScreen()),
      ),
    ),
    StaffScreenItem(
      key: 'tickerControl',
      sectionTitle: 'واجهة المتجر والعروض',
      sectionTitleEn: 'Storefront & Offers',
      sectionIcon: Icons.storefront_rounded,
      title: 'شريط الأخبار الحي',
      titleEn: 'Live Activity Ticker',
      subtitle: 'التحكم المباشر وإعلان يدوي',
      subtitleEn: 'Live control & manual alert',
      icon: Icons.campaign_rounded,
      color: const Color(0xFF0056D2),
      onTap: (context) => showModalBottomSheet(
        context: context,
        isScrollControlled: true,
        backgroundColor: Colors.transparent,
        builder: (_) => const TickerControlBottomSheet(),
      ),
    ),
    StaffScreenItem(
      key: 'cashbackControl',
      sectionTitle: 'واجهة المتجر والعروض',
      sectionTitleEn: 'Storefront & Offers',
      sectionIcon: Icons.storefront_rounded,
      title: 'كاش باك الأمانة',
      titleEn: 'Loyalty Cashback',
      subtitle: 'نسبة الكاش باك والحد الأدنى',
      subtitleEn: 'Cashback rate & minimum',
      icon: Icons.verified_rounded,
      color: Colors.green.shade700,
      onTap: (context) => showModalBottomSheet(
        context: context,
        isScrollControlled: true,
        backgroundColor: Colors.transparent,
        builder: (_) => const CashbackControlBottomSheet(),
      ),
    ),

    // 8. الدفع والدعم الفني الذكي
    StaffScreenItem(
      key: 'paymentGateways',
      sectionTitle: 'الدفع والدعم الفني الذكي',
      sectionTitleEn: 'Payments & Smart Support',
      sectionIcon: Icons.support_agent_rounded,
      title: 'طرق الدفع والتحصيل',
      titleEn: 'Payment Gateways',
      subtitle: 'إدارة المحافظ والـ QR',
      subtitleEn: 'Manage wallets & QR',
      icon: Icons.qr_code_2_rounded,
      color: const Color(0xFFFF9F0A),
      onTap: (context) => showModalBottomSheet(
        context: context,
        isScrollControlled: true,
        backgroundColor: Colors.transparent,
        builder: (_) => const PaymentGatewaysBottomSheet(),
      ),
    ),
    StaffScreenItem(
      key: 'naasehControl',
      sectionTitle: 'الدفع والدعم الفني الذكي',
      sectionTitleEn: 'Payments & Smart Support',
      sectionIcon: Icons.support_agent_rounded,
      title: 'المساعد الذكي ناصح ✨',
      titleEn: 'Naaseh AI Assistant ✨',
      subtitle: 'الدعم الفني، السياسات، والصوت',
      subtitleEn: 'Support, policies & voice',
      icon: Icons.auto_awesome_rounded,
      color: const Color(0xFF0D1B2A),
      onTap: (context) => showModalBottomSheet(
        context: context,
        isScrollControlled: true,
        backgroundColor: Colors.transparent,
        builder: (_) => const NaasehControlBottomSheet(),
      ),
    ),

    // 9. الإدارة والصلاحيات والمطابقة
    StaffScreenItem(
      key: 'staffManagement',
      sectionTitle: 'الإدارة والصلاحيات والمطابقة',
      sectionTitleEn: 'Admin, Roles & Audit',
      sectionIcon: Icons.admin_panel_settings_rounded,
      title: 'فريق العمل والصلاحيات',
      titleEn: 'Team & Permissions',
      subtitle: 'تخصيص الشاشات للمستخدمين',
      subtitleEn: 'Assign screens to staff',
      icon: Icons.group_add_rounded,
      color: Colors.blueGrey,
      onTap: (context) => showModalBottomSheet(
        context: context,
        isScrollControlled: true,
        backgroundColor: Colors.transparent,
        builder: (_) => const StaffManagementBottomSheet(),
      ),
    ),
    StaffScreenItem(
      key: 'reconciliation',
      sectionTitle: 'الإدارة والصلاحيات والمطابقة',
      sectionTitleEn: 'Admin, Roles & Audit',
      sectionIcon: Icons.admin_panel_settings_rounded,
      title: 'المطابقة والتدقيق',
      titleEn: 'Reconciliation & Audit',
      subtitle: 'فحص العجز والزيادة مالياً',
      subtitleEn: 'Financial shortage/surplus check',
      icon: Icons.fact_check_outlined,
      color: const Color(0xFF00796B),
      onTap: (context) => showModalBottomSheet(
        context: context,
        isScrollControlled: true,
        backgroundColor: Colors.transparent,
        builder: (_) => const ReconciliationBottomSheet(),
      ),
    ),
    StaffScreenItem(
      key: 'appUpdates',
      sectionTitle: 'الإدارة والصلاحيات والمطابقة',
      sectionTitleEn: 'Admin, Roles & Audit',
      sectionIcon: Icons.admin_panel_settings_rounded,
      title: 'تحديثات التطبيق',
      titleEn: 'App Updates',
      subtitle: 'رقم الإصدار وإشعار التحديث',
      subtitleEn: 'Build number & update alert',
      icon: Icons.system_update_rounded,
      color: const Color(0xFF0056D2),
      onTap: (context) => Navigator.push(
        context,
        MaterialPageRoute(builder: (_) => const AppUpdateAdminScreen()),
      ),
    ),
  ];

  /// خريطة الأسماء العربية (للتوافق المباشر مع أي استدعاء قديم)
  static Map<String, String> get allSystemScreens => {
    for (final item in allScreens) item.key: item.title,
  };

  /// خريطة الأسماء المترجمة حسب لغة التطبيق
  static Map<String, String> localizedSystemScreens(bool isArabic) => {
    for (final item in allScreens) item.key: item.getTitle(isArabic),
  };
}

class StaffPermissionsScreen extends StatelessWidget {
  const StaffPermissionsScreen({super.key});

  Widget _buildSectionTitle(String title, IconData icon) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Row(
        children: [
          Icon(icon, size: 22, color: const Color(0xFF0D1B2A)),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              title,
              style: const TextStyle(
                fontFamily: 'Cairo',
                fontWeight: FontWeight.bold,
                fontSize: 16,
                color: Color(0xFF0D1B2A),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildActionCard(BuildContext context, StaffScreenItem item, bool isArabic) {
    return Card(
      elevation: 0,
      color: Colors.white,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: BorderSide(color: item.color.withAlpha(153), width: 1.5),
      ),
      child: InkWell(
        onTap: () {
          HapticFeedback.selectionClick();
          item.onTap(context);
        },
        borderRadius: BorderRadius.circular(16),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 8.0, vertical: 12.0),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              CircleAvatar(
                radius: 22,
                backgroundColor: item.color.withAlpha(26),
                child: Icon(item.icon, size: 26, color: item.color),
              ),
              const SizedBox(height: 10),
              Text(
                item.getTitle(isArabic),
                style: const TextStyle(
                  fontSize: 14,
                  fontWeight: FontWeight.bold,
                  fontFamily: 'Cairo',
                  color: Color(0xFF0D1B2A),
                  height: 1.2,
                ),
                textAlign: TextAlign.center,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
              const SizedBox(height: 4),
              Text(
                item.getSubtitle(isArabic),
                style: TextStyle(
                  fontSize: 11,
                  fontFamily: 'Cairo',
                  color: Colors.grey.shade600,
                ),
                textAlign: TextAlign.center,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    const Color primaryNavy = Color(0xFF0D1B2A);
    const Color bgColor = Color(0xFFF5F7FA);
    final bool isArabic = context.isArabic;
    final user = FirebaseAuth.instance.currentUser;
    final String? email = user?.email;

    return Directionality(
      textDirection: context.appDirection,
      child: Scaffold(
        backgroundColor: bgColor,
        body: Column(
          children: [
            // الهيدر المتناسق مع هوية التطبيق
            Container(
              width: double.infinity,
              padding: EdgeInsets.only(
                top: MediaQuery.of(context).padding.top + 16,
                left: 16,
                right: 16,
                bottom: 20,
              ),
              decoration: const BoxDecoration(
                color: primaryNavy,
                borderRadius: BorderRadius.only(
                  bottomLeft: Radius.circular(30),
                  bottomRight: Radius.circular(30),
                ),
              ),
              child: Column(
                children: [
                  Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      const Icon(
                        Icons.admin_panel_settings_rounded,
                        color: Color(0xFFFF9F0A),
                        size: 24,
                      ),
                      const SizedBox(width: 8),
                      Text(
                        context.tr('صلاحياتي', 'My Permissions'),
                        style: const TextStyle(
                          fontFamily: 'Cairo',
                          fontWeight: FontWeight.bold,
                          fontSize: 19,
                          color: Colors.white,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 6),
                  if (email != null)
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 14,
                        vertical: 3,
                      ),
                      decoration: BoxDecoration(
                        color: Colors.orange.withAlpha(28),
                        borderRadius: BorderRadius.circular(20),
                        border: Border.all(
                          color: Colors.orange.withAlpha(140),
                          width: 1,
                        ),
                      ),
                      child: Text(
                        email,
                        textDirection: TextDirection.ltr,
                        style: const TextStyle(
                          fontFamily: 'Cairo',
                          fontSize: 12,
                          color: Color(0xFFFF9F0A),
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                    ),
                ],
              ),
            ),

            // عرض الكروت المسموح بها لايف من الفاير بيز
            Expanded(
              child: email == null
                  ? Center(
                child: Text(
                  context.tr('يرجى تسجيل الدخول أولاً', 'Please sign in first'),
                  style: const TextStyle(fontFamily: 'Cairo', fontSize: 15),
                ),
              )
                  : StreamBuilder<DocumentSnapshot>(
                stream: FirebaseFirestore.instance
                    .collection('staff_roles')
                    .doc(email)
                    .snapshots(),
                builder: (context, snapshot) {
                  if (snapshot.connectionState == ConnectionState.waiting) {
                    return const Center(
                      child: CircularProgressIndicator(
                        color: Color(0xFFFF9F0A),
                      ),
                    );
                  }

                  if (!snapshot.hasData || !snapshot.data!.exists) {
                    return _buildEmptyState(context);
                  }

                  final data = snapshot.data!.data() as Map<String, dynamic>?;
                  final bool isSuperAdmin = data?['isAdmin'] == true;
                  final List<String> allowedKeys =
                  ((data?['allowedScreens'] ?? []) as List)
                      .map((e) => e.toString())
                      .toList();

                  final List<StaffScreenItem> visibleItems = isSuperAdmin
                      ? StaffPermissionsRegistry.allScreens
                      : StaffPermissionsRegistry.allScreens
                      .where((item) => allowedKeys.contains(item.key))
                      .toList();

                  if (visibleItems.isEmpty) {
                    return _buildEmptyState(context);
                  }

                  // تجميع الكروت المسموح بها حسب أقسامها بترتيب لوحة التحكم
                  final Map<String, _ScreenList> groupedSections = {};
                  for (final item in visibleItems) {
                    groupedSections
                        .putIfAbsent(item.getSectionTitle(isArabic), () => [])
                        .add(item);
                  }

                  return SingleChildScrollView(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 16.0,
                      vertical: 16.0,
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        for (final entry in groupedSections.entries) ...[
                          _buildSectionTitle(
                            entry.key,
                            entry.value.first.sectionIcon,
                          ),
                          GridView.count(
                            crossAxisCount: 2,
                            crossAxisSpacing: 12,
                            mainAxisSpacing: 12,
                            shrinkWrap: true,
                            physics: const NeverScrollableScrollPhysics(),
                            childAspectRatio: 1.1,
                            children: entry.value
                                .map((item) => _buildActionCard(context, item, isArabic))
                                .toList(),
                          ),
                          const SizedBox(height: 24),
                        ],
                        const SizedBox(height: 16),
                      ],
                    ),
                  );
                },
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildEmptyState(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24.0),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(
              Icons.lock_outline_rounded,
              size: 64,
              color: Colors.grey.shade400,
            ),
            const SizedBox(height: 12),
            Text(
              context.tr(
                'لا توجد صلاحيات مفعّلة لحسابك حالياً',
                'No permissions are currently enabled for your account',
              ),
              textAlign: TextAlign.center,
              style: const TextStyle(
                fontFamily: 'Cairo',
                fontSize: 16,
                fontWeight: FontWeight.bold,
                color: Color(0xFF0D1B2A),
              ),
            ),
            const SizedBox(height: 6),
            Text(
              context.tr(
                'بمجرد منحك أي صلاحية من الإدارة ستظهر لك هنا فوراً.',
                'Once management grants you any permission, it will appear here immediately.',
              ),
              textAlign: TextAlign.center,
              style: TextStyle(
                fontFamily: 'Cairo',
                fontSize: 13,
                color: Colors.grey.shade600,
              ),
            ),
          ],
        ),
      ),
    );
  }
}