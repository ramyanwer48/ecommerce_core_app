import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:ecommerce_core_app/core/localization/locale_cubit.dart';
import 'package:ecommerce_core_app/features/admin/ui/manage_products_screen.dart';
import 'package:ecommerce_core_app/features/admin/ui/widgets/ai_product_comparison_sheet.dart';
import 'package:ecommerce_core_app/features/on_demand/core/on_demand_ui.dart';
import 'package:ecommerce_core_app/features/on_demand/logic/on_demand_cubit.dart';
import 'package:ecommerce_core_app/features/on_demand/logic/on_demand_state.dart';
import 'package:ecommerce_core_app/features/on_demand/ui/on_demand_products_screen.dart';

class UnifiedProductsHubScreen extends StatefulWidget {
  final int initialTabIndex;

  const UnifiedProductsHubScreen({
    super.key,
    this.initialTabIndex = 0,
  });

  @override
  State<UnifiedProductsHubScreen> createState() =>
      _UnifiedProductsHubScreenState();
}

class _UnifiedProductsHubScreenState extends State<UnifiedProductsHubScreen>
    with SingleTickerProviderStateMixin {
  late final TabController _tabController;

  @override
  void initState() {
    super.initState();
    _tabController = TabController(
      length: 2,
      vsync: this,
      initialIndex: widget.initialTabIndex.clamp(0, 1),
    );
  }

  @override
  void dispose() {
    _tabController.dispose();
    super.dispose();
  }

  void _handleBack() {
    if (Navigator.canPop(context)) {
      Navigator.pop(context);
    }
  }

  @override
  Widget build(BuildContext context) {
    final bool isArabic = context.isArabic;

    return Directionality(
      textDirection: context.appDirection,
      child: Scaffold(
        backgroundColor: OnDemandUI.lightBg,
        appBar: AppBar(
          automaticallyImplyLeading: false,
          backgroundColor: OnDemandUI.brandNavy,
          foregroundColor: Colors.white,
          elevation: 0,
          centerTitle: true,
          leadingWidth: isArabic ? 112 : 52,
          leading: isArabic
              ? Padding(
            padding: const EdgeInsets.only(right: 8, top: 8, bottom: 8),
            child: _buildCompareButton(context),
          )
              : IconButton(
            icon: const Icon(
              Icons.arrow_back_ios_new_rounded,
              color: Colors.white,
              size: 20,
            ),
            onPressed: _handleBack,
          ),
          title: Text(
            context.tr('إدارة المنتجات والكتالوج', 'Products & Catalog Hub'),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(
              fontFamily: OnDemandUI.fontFamily,
              fontWeight: FontWeight.bold,
              fontSize: 16.5,
              color: Colors.white,
            ),
          ),
          actions: isArabic
              ? [
            IconButton(
              icon: const Icon(
                Icons.arrow_forward_ios_rounded,
                color: Colors.white,
                size: 20,
              ),
              onPressed: _handleBack,
            ),
            const SizedBox(width: 4),
          ]
              : [
            Padding(
              padding: const EdgeInsets.only(right: 10, top: 8, bottom: 8),
              child: _buildCompareButton(context),
            ),
          ],
          bottom: PreferredSize(
            preferredSize: const Size.fromHeight(50),
            child: Container(
              color: OnDemandUI.brandNavy,
              child: StreamBuilder<QuerySnapshot>(
                stream: FirebaseFirestore.instance
                    .collection('products')
                    .snapshots(),
                builder: (context, stockSnap) {
                  final int stockCount = stockSnap.data?.docs.length ?? 0;

                  return BlocBuilder<OnDemandCubit, OnDemandState>(
                    builder: (context, odState) {
                      final int odCount = odState.products
                          .where((p) => !p.isArchived)
                          .length;

                      return TabBar(
                        controller: _tabController,
                        indicatorColor: OnDemandUI.brandOrange,
                        indicatorWeight: 3.2,
                        labelColor: OnDemandUI.brandOrange,
                        unselectedLabelColor: Colors.white70,
                        labelStyle: const TextStyle(
                          fontFamily: OnDemandUI.fontFamily,
                          fontWeight: FontWeight.bold,
                          fontSize: 13,
                        ),
                        unselectedLabelStyle: const TextStyle(
                          fontFamily: OnDemandUI.fontFamily,
                          fontWeight: FontWeight.w600,
                          fontSize: 12.5,
                        ),
                        tabs: [
                          Tab(
                            child: Row(
                              mainAxisAlignment: MainAxisAlignment.center,
                              children: [
                                const Icon(Icons.inventory_2_rounded, size: 17),
                                const SizedBox(width: 6),
                                Flexible(
                                  child: Text(
                                    context.tr(
                                      'المخزون (${context.fmtNum(stockCount)})',
                                      'Stock ($stockCount)',
                                    ),
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          Tab(
                            child: Row(
                              mainAxisAlignment: MainAxisAlignment.center,
                              children: [
                                const Icon(
                                  Icons.local_shipping_rounded,
                                  size: 17,
                                ),
                                const SizedBox(width: 6),
                                Flexible(
                                  child: Text(
                                    context.tr(
                                      'التوريد (${context.fmtNum(odCount)})',
                                      'On-Demand ($odCount)',
                                    ),
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ],
                      );
                    },
                  );
                },
              ),
            ),
          ),
        ),
        body: TabBarView(
          controller: _tabController,
          children: const [
            ManageProductsScreen(embedded: true),
            OnDemandProductsScreen(embedded: true),
          ],
        ),
      ),
    );
  }

  Widget _buildCompareButton(BuildContext context) {
    return InkWell(
      onTap: () => AiProductComparisonSheet.show(context),
      borderRadius: BorderRadius.circular(10),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
        decoration: BoxDecoration(
          color: OnDemandUI.brandOrange.withValues(alpha: 0.18),
          borderRadius: BorderRadius.circular(10),
          border: Border.all(
            color: OnDemandUI.brandOrange,
            width: 1.2,
          ),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            const Icon(
              Icons.balance_rounded,
              size: 15,
              color: OnDemandUI.brandOrange,
            ),
            const SizedBox(width: 4),
            Text(
              context.tr('مقارنة AI', 'Compare'),
              style: const TextStyle(
                fontFamily: OnDemandUI.fontFamily,
                color: OnDemandUI.brandOrange,
                fontSize: 11,
                fontWeight: FontWeight.bold,
              ),
            ),
          ],
        ),
      ),
    );
  }
}