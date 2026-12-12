import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:cloud_functions/cloud_functions.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:ecommerce_core_app/core/localization/locale_cubit.dart';
import 'package:ecommerce_core_app/features/admin/ui/widgets/product_intelligence_helpers.dart';
import 'package:ecommerce_core_app/features/on_demand/core/on_demand_ui.dart';
import 'package:ecommerce_core_app/features/on_demand/data/models/on_demand_config_model.dart';
import 'package:ecommerce_core_app/features/on_demand/data/models/on_demand_product_model.dart';

class ComparableProductItem {
  final String keyId;
  final String id;
  final bool isStock;
  final String name;
  final String brand;
  final String modelNumber;
  final String category;
  final double sellingPrice;
  final double baseCost;
  final String description;
  final String warranty;
  final int stockQty;

  const ComparableProductItem({
    required this.keyId,
    required this.id,
    required this.isStock,
    required this.name,
    required this.brand,
    required this.modelNumber,
    required this.category,
    required this.sellingPrice,
    required this.baseCost,
    required this.description,
    required this.warranty,
    required this.stockQty,
  });

  Map<String, dynamic> toPayload() => {
    'id': id,
    'source': isStock ? 'owned_stock' : 'on_demand',
    'name': name,
    'brand': brand,
    'modelNumber': modelNumber,
    'category': category,
    'sellingPrice': sellingPrice,
    'costPrice': baseCost,
    'description': description,
    'warranty': warranty,
    'stockQty': stockQty,
  };
}

class AiProductComparisonSheet extends StatefulWidget {
  const AiProductComparisonSheet({super.key});

  static Future<void> show(BuildContext context) {
    return showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => const AiProductComparisonSheet(),
    );
  }

  @override
  State<AiProductComparisonSheet> createState() =>
      _AiProductComparisonSheetState();
}

class _AiProductComparisonSheetState extends State<AiProductComparisonSheet> {
  final TextEditingController _searchCtrl = TextEditingController();
  final Set<String> _selectedKeys = <String>{};

  bool _isLoadingCatalog = true;
  bool _isComparing = false;
  String _sourceFilter = 'all'; // all | stock | on_demand
  String _searchQuery = '';
  String? _errorMsg;

  List<ComparableProductItem> _allItems = [];
  Map<String, dynamic>? _comparisonResult;

  @override
  void initState() {
    super.initState();
    _loadAllProducts();
  }

  @override
  void dispose() {
    _searchCtrl.dispose();
    super.dispose();
  }

  Future<void> _loadAllProducts() async {
    try {
      final fs = FirebaseFirestore.instance;
      final results = await Future.wait([
        fs.collection('on_demand_settings').doc('main_config').get(),
        fs.collection('products').get(),
        fs.collection('on_demand_products').get(),
      ]);

      final configSnap = results[0] as DocumentSnapshot;
      final config = configSnap.exists && configSnap.data() != null
          ? OnDemandConfigModel.fromJson(
        Map<String, dynamic>.from(configSnap.data() as Map),
      )
          : OnDemandConfigModel.defaults();

      final stockSnap = results[1] as QuerySnapshot;
      final odSnap = results[2] as QuerySnapshot;

      final List<ComparableProductItem> loaded = [];

      for (final doc in stockSnap.docs) {
        final data = Map<String, dynamic>.from((doc.data() as Map?) ?? const {});
        final name = (data['name'] ?? '').toString().trim();
        if (name.isEmpty) continue;
        final cost = ProductIntelligenceHelpers.extractStockCost(data);
        loaded.add(
          ComparableProductItem(
            keyId: 'stock_${doc.id}',
            id: doc.id,
            isStock: true,
            name: name,
            brand: (data['brand'] ?? '').toString().trim(),
            modelNumber: (data['modelNumber'] ?? '').toString().trim(),
            category: (data['category'] ?? '').toString().trim(),
            sellingPrice: odParseDouble(data['price']),
            baseCost: cost.effectiveCost,
            description: (data['description'] ?? '').toString().trim(),
            warranty: (data['warranty'] ?? '').toString().trim(),
            stockQty: odParseInt(data['stockQuantity']),
          ),
        );
      }

      for (final doc in odSnap.docs) {
        final data = Map<String, dynamic>.from((doc.data() as Map?) ?? const {});
        final od = OnDemandProductModel.fromJson(data, doc.id);
        if (od.isArchived || od.name.trim().isEmpty) continue;
        final best = od.bestOffer(config);
        loaded.add(
          ComparableProductItem(
            keyId: 'od_${doc.id}',
            id: doc.id,
            isStock: false,
            name: od.name,
            brand: od.brand,
            modelNumber: od.modelNumber,
            category: od.category,
            sellingPrice: od.effectiveSellingPrice(config),
            baseCost: best?.wholesalePrice ?? 0.0,
            description: od.description,
            warranty: '',
            stockQty: 0,
          ),
        );
      }

      loaded.sort((a, b) => a.name.compareTo(b.name));

      if (!mounted) return;
      setState(() {
        _allItems = loaded;
        _isLoadingCatalog = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _isLoadingCatalog = false;
        _errorMsg = '$e';
      });
    }
  }

  Future<void> _runAiComparison() async {
    final isArabic = context.isArabicRead;
    if (_selectedKeys.length < 2) {
      await OnDemandUI.showStatusDialog(
        context: context,
        title: isArabic ? 'تنبيه' : 'Notice',
        message: isArabic
            ? 'اختر منتجين على الأقل (حتى 6 منتجات) لبدء المقارنة'
            : 'Select at least 2 products (up to 6) to compare',
        isError: true,
      );
      return;
    }

    final online = await OnDemandUI.hasInternetConnection();
    if (!online) {
      if (mounted) await OnDemandUI.showOfflineDialog(context);
      return;
    }

    final picked =
    _allItems.where((i) => _selectedKeys.contains(i.keyId)).toList();

    setState(() {
      _isComparing = true;
      _errorMsg = null;
    });

    try {
      final callable = FirebaseFunctions.instance.httpsCallable(
        'compareProductsWithAi',
        options: HttpsCallableOptions(timeout: const Duration(seconds: 90)),
      );
      final response = await callable.call({
        'products': picked.map((e) => e.toPayload()).toList(),
        'storeName': 'RAMY STORE',
        'language': isArabic ? 'ar' : 'en',
      });

      final data = response.data is Map
          ? Map<String, dynamic>.from(response.data as Map)
          : <String, dynamic>{'summary': response.data.toString()};

      if (!mounted) return;
      setState(() {
        _comparisonResult = data;
        _isComparing = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _isComparing = false;
        _errorMsg = isArabic
            ? 'تعذر تشغيل المقارنة الذكية:\n$e'
            : 'AI comparison failed:\n$e';
      });
    }
  }

  Future<void> _copyText(String text, String toastLabel) async {
    await Clipboard.setData(ClipboardData(text: text));
    if (!mounted) return;
    await OnDemandUI.showStatusDialog(
      context: context,
      title: context.tr('تم النسخ', 'Copied'),
      message: toastLabel,
    );
  }

  String _buildFullCopyableReport(Map<String, dynamic> data, bool isArabic) {
    final buf = StringBuffer();
    final summary = (data['summary'] ?? '').toString().trim();
    if (summary.isNotEmpty) {
      buf.writeln(isArabic ? '📌 الخلاصة:' : '📌 Summary:');
      buf.writeln(summary);
      buf.writeln();
    }
    final ranking = data['ranking'] is List ? data['ranking'] as List : const [];
    if (ranking.isNotEmpty) {
      buf.writeln(isArabic ? '🏆 الترتيب من الأفضل للأقل:' : '🏆 Ranking:');
      for (final raw in ranking) {
        if (raw is! Map) continue;
        final rank = raw['rank'] ?? '';
        final name = raw['name'] ?? '';
        final score = raw['score'] ?? '';
        final bestFor = raw['bestFor'] ?? '';
        buf.writeln('#$rank — $name ($score/10) | $bestFor');
        final pros = raw['pros'] is List ? raw['pros'] as List : const [];
        final cons = raw['cons'] is List ? raw['cons'] as List : const [];
        if (pros.isNotEmpty) {
          buf.writeln('  ✅ المميزات: ${pros.join(' • ')}');
        }
        if (cons.isNotEmpty) {
          buf.writeln('  ⚠️ العيوب: ${cons.join(' • ')}');
        }
      }
      buf.writeln();
    }
    final script = (data['videoScript'] ?? '').toString().trim();
    if (script.isNotEmpty) {
      buf.writeln(isArabic ? '🎬 سكريبت فيديو الريفيو:' : '🎬 Review Script:');
      buf.writeln(script);
    }
    return buf.toString().trim();
  }

  @override
  Widget build(BuildContext context) {
    final isArabic = context.isArabic;

    final filtered = _allItems.where((item) {
      if (_sourceFilter == 'stock' && !item.isStock) return false;
      if (_sourceFilter == 'on_demand' && item.isStock) return false;
      if (_searchQuery.trim().isNotEmpty) {
        final q = _searchQuery.trim().toLowerCase();
        return item.name.toLowerCase().contains(q) ||
            item.brand.toLowerCase().contains(q) ||
            item.category.toLowerCase().contains(q);
      }
      return true;
    }).toList();

    return Directionality(
      textDirection: context.appDirection,
      child: Container(
        height: MediaQuery.of(context).size.height * 0.92,
        padding: EdgeInsets.only(
          bottom: MediaQuery.of(context).viewInsets.bottom,
        ),
        decoration: const BoxDecoration(
          color: OnDemandUI.lightBg,
          borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            // Header
            Container(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 14),
              decoration: const BoxDecoration(
                color: OnDemandUI.brandNavy,
                borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
              ),
              child: Column(
                children: [
                  Container(
                    width: 40,
                    height: 4,
                    margin: const EdgeInsets.only(bottom: 10),
                    decoration: BoxDecoration(
                      color: Colors.white24,
                      borderRadius: BorderRadius.circular(10),
                    ),
                  ),
                  Row(
                    children: [
                      const Icon(
                        Icons.balance_rounded,
                        color: OnDemandUI.brandOrange,
                        size: 23,
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          context.tr(
                            'محلل مقارنة المنتجات وسكريبت الريفيو (AI)',
                            'AI Product Comparator & Review Script',
                          ),
                          style: const TextStyle(
                            fontFamily: OnDemandUI.fontFamily,
                            color: Colors.white,
                            fontSize: 14.5,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                      ),
                      IconButton(
                        onPressed: () => Navigator.pop(context),
                        icon: const Icon(
                          Icons.close_rounded,
                          color: Colors.white,
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),

            // Body
            Expanded(
              child: _isComparing
                  ? Center(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const CircularProgressIndicator(
                      color: OnDemandUI.brandOrange,
                    ),
                    const SizedBox(height: 14),
                    Text(
                      context.tr(
                        'جاري تحليل المواصفات والترتيب وكتابة سكريبت الفيديو...',
                        'Analyzing specs, ranking & writing video script...',
                      ),
                      textAlign: TextAlign.center,
                      style: const TextStyle(
                        fontFamily: OnDemandUI.fontFamily,
                        fontWeight: FontWeight.bold,
                        color: OnDemandUI.brandNavy,
                      ),
                    ),
                  ],
                ),
              )
                  : _comparisonResult != null
                  ? _buildResultView(context, _comparisonResult!, isArabic)
                  : _buildSelectionView(context, filtered, isArabic),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildSelectionView(
      BuildContext context,
      List<ComparableProductItem> filtered,
      bool isArabic,
      ) {
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(14, 12, 14, 8),
          child: Column(
            children: [
              TextField(
                controller: _searchCtrl,
                onChanged: (v) => setState(() => _searchQuery = v),
                style: const TextStyle(
                  fontFamily: OnDemandUI.fontFamily,
                  fontSize: 13,
                  color: OnDemandUI.brandNavy,
                ),
                decoration: OnDemandUI.fieldDecoration(
                  context.tr(
                    'ابحث بالاسم أو القسم (مثلاً: ماوس، شاحن، لابتوب)...',
                    'Search by name or category (e.g. mouse, laptop)...',
                  ),
                  prefixIcon: Icons.search_rounded,
                  isLight: true,
                ),
              ),
              const SizedBox(height: 8),
              Row(
                children: [
                  _filterChip('all', context.tr('الكل', 'All')),
                  const SizedBox(width: 6),
                  _filterChip('stock', context.tr('المخزون', 'Stock')),
                  const SizedBox(width: 6),
                  _filterChip('on_demand', context.tr('التوريد', 'On-Demand')),
                  const Spacer(),
                  Text(
                    isArabic
                        ? 'محدد: ${context.fmtNum(_selectedKeys.length)} / ٦'
                        : 'Selected: ${_selectedKeys.length} / 6',
                    style: const TextStyle(
                      fontFamily: OnDemandUI.fontFamily,
                      fontSize: 12,
                      fontWeight: FontWeight.bold,
                      color: OnDemandUI.brandOrange,
                    ),
                  ),
                ],
              ),
              if (_errorMsg != null) ...[
                const SizedBox(height: 8),
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    color: OnDemandUI.dangerRed.withValues(alpha: 0.08),
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(
                      color: OnDemandUI.dangerRed.withValues(alpha: 0.45),
                    ),
                  ),
                  child: Text(
                    _errorMsg!,
                    style: const TextStyle(
                      fontFamily: OnDemandUI.fontFamily,
                      fontSize: 11.5,
                      color: OnDemandUI.dangerRed,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                ),
              ],
            ],
          ),
        ),
        Expanded(
          child: _isLoadingCatalog
              ? const Center(
            child: CircularProgressIndicator(
              color: OnDemandUI.brandOrange,
            ),
          )
              : filtered.isEmpty
              ? Center(
            child: Text(
              context.tr(
                'لا توجد منتجات مطابقة',
                'No matching products',
              ),
              style: const TextStyle(
                fontFamily: OnDemandUI.fontFamily,
                color: OnDemandUI.lightMutedText,
              ),
            ),
          )
              : ListView.builder(
            padding: const EdgeInsets.fromLTRB(14, 4, 14, 16),
            itemCount: filtered.length,
            itemBuilder: (context, index) {
              final item = filtered[index];
              final isPicked = _selectedKeys.contains(item.keyId);
              return InkWell(
                onTap: () {
                  setState(() {
                    if (isPicked) {
                      _selectedKeys.remove(item.keyId);
                    } else if (_selectedKeys.length < 6) {
                      _selectedKeys.add(item.keyId);
                    }
                  });
                },
                borderRadius: BorderRadius.circular(12),
                child: Container(
                  margin: const EdgeInsets.only(bottom: 8),
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 10,
                  ),
                  decoration: BoxDecoration(
                    color: isPicked
                        ? OnDemandUI.brandOrange
                        .withValues(alpha: 0.12)
                        : Colors.white,
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(
                      color: isPicked
                          ? OnDemandUI.brandOrange
                          : OnDemandUI.lightBorder,
                      width: isPicked ? 1.6 : 1,
                    ),
                  ),
                  child: Row(
                    children: [
                      Icon(
                        isPicked
                            ? Icons.check_box_rounded
                            : Icons.check_box_outline_blank_rounded,
                        color: isPicked
                            ? OnDemandUI.brandOrange
                            : OnDemandUI.lightMutedText,
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Column(
                          crossAxisAlignment:
                          CrossAxisAlignment.start,
                          children: [
                            Text(
                              item.name,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                fontFamily: OnDemandUI.fontFamily,
                                fontWeight: FontWeight.bold,
                                fontSize: 13,
                                color: OnDemandUI.brandNavy,
                              ),
                            ),
                            Text(
                              '${item.isStock ? (isArabic ? 'مخزون' : 'Stock') : (isArabic ? 'توريد' : 'On-Demand')} • ${item.category} • ${OnDemandUI.formatMoney(context, item.sellingPrice)}',
                              style: const TextStyle(
                                fontFamily: OnDemandUI.fontFamily,
                                fontSize: 11,
                                color: OnDemandUI.lightMutedText,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              );
            },
          ),
        ),
        Container(
          padding: const EdgeInsets.fromLTRB(14, 10, 14, 14),
          decoration: const BoxDecoration(
            color: Colors.white,
            border: Border(top: BorderSide(color: OnDemandUI.lightBorder)),
          ),
          child: SafeArea(
            top: false,
            child: SizedBox(
              height: 48,
              child: ElevatedButton.icon(
                onPressed: _selectedKeys.length >= 2 ? _runAiComparison : null,
                style: ElevatedButton.styleFrom(
                  backgroundColor: OnDemandUI.brandNavy,
                  foregroundColor: OnDemandUI.brandOrange,
                  disabledBackgroundColor: Colors.grey.shade300,
                  elevation: 0,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(12),
                  ),
                ),
                icon: const Icon(Icons.auto_awesome_rounded),
                label: Text(
                  isArabic
                      ? 'تحليل ومقارنة (${context.fmtNum(_selectedKeys.length)}) منتجات الآن'
                      : 'Analyze & Compare (${_selectedKeys.length}) Products',
                  style: const TextStyle(
                    fontFamily: OnDemandUI.fontFamily,
                    fontSize: 14,
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildResultView(
      BuildContext context,
      Map<String, dynamic> data,
      bool isArabic,
      ) {
    final summary = (data['summary'] ?? '').toString().trim();
    final ranking = data['ranking'] is List ? data['ranking'] as List : const [];
    final videoScript = (data['videoScript'] ?? '').toString().trim();

    return Column(
      children: [
        Expanded(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (summary.isNotEmpty)
                  Container(
                    padding: const EdgeInsets.all(12),
                    margin: const EdgeInsets.only(bottom: 12),
                    decoration: BoxDecoration(
                      color: OnDemandUI.brandNavy,
                      borderRadius: BorderRadius.circular(14),
                      border: Border.all(color: OnDemandUI.brandOrange),
                    ),
                    child: Text(
                      summary,
                      style: const TextStyle(
                        fontFamily: OnDemandUI.fontFamily,
                        color: Colors.white,
                        fontSize: 12.8,
                        height: 1.55,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                ...ranking.map((raw) {
                  if (raw is! Map) return const SizedBox.shrink();
                  final m = Map<String, dynamic>.from(raw);
                  final rank = m['rank']?.toString() ?? '-';
                  final name = (m['name'] ?? '').toString();
                  final score = m['score']?.toString() ?? '';
                  final bestFor = (m['bestFor'] ?? '').toString();
                  final pros = m['pros'] is List ? m['pros'] as List : const [];
                  final cons = m['cons'] is List ? m['cons'] as List : const [];

                  return Container(
                    margin: const EdgeInsets.only(bottom: 10),
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: Colors.white,
                      borderRadius: BorderRadius.circular(14),
                      border: Border.all(
                        color: rank == '1'
                            ? OnDemandUI.brandOrange
                            : OnDemandUI.lightBorder,
                        width: rank == '1' ? 1.8 : 1.1,
                      ),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            CircleAvatar(
                              radius: 14,
                              backgroundColor: rank == '1'
                                  ? OnDemandUI.brandOrange
                                  : OnDemandUI.brandNavy,
                              child: Text(
                                '#$rank',
                                style: TextStyle(
                                  fontFamily: OnDemandUI.fontFamily,
                                  fontSize: 11,
                                  fontWeight: FontWeight.bold,
                                  color: rank == '1'
                                      ? OnDemandUI.brandNavy
                                      : Colors.white,
                                ),
                              ),
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              child: Text(
                                name,
                                style: const TextStyle(
                                  fontFamily: OnDemandUI.fontFamily,
                                  fontSize: 13.5,
                                  fontWeight: FontWeight.bold,
                                  color: OnDemandUI.brandNavy,
                                ),
                              ),
                            ),
                            if (score.isNotEmpty)
                              Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 8,
                                  vertical: 3,
                                ),
                                decoration: BoxDecoration(
                                  color: OnDemandUI.brandOrange
                                      .withValues(alpha: 0.16),
                                  borderRadius: BorderRadius.circular(8),
                                ),
                                child: Text(
                                  '$score/10',
                                  style: const TextStyle(
                                    fontFamily: OnDemandUI.fontFamily,
                                    fontSize: 11.5,
                                    fontWeight: FontWeight.bold,
                                    color: OnDemandUI.brandNavy,
                                  ),
                                ),
                              ),
                          ],
                        ),
                        if (bestFor.isNotEmpty) ...[
                          const SizedBox(height: 6),
                          Text(
                            isArabic
                                ? '🎯 الأنسب لـ: $bestFor'
                                : '🎯 Best for: $bestFor',
                            style: const TextStyle(
                              fontFamily: OnDemandUI.fontFamily,
                              fontSize: 11.8,
                              fontWeight: FontWeight.bold,
                              color: Colors.indigo,
                            ),
                          ),
                        ],
                        if (pros.isNotEmpty) ...[
                          const SizedBox(height: 6),
                          ...pros.map(
                                (p) => Text(
                              '✅ $p',
                              style: TextStyle(
                                fontFamily: OnDemandUI.fontFamily,
                                fontSize: 11.8,
                                color: Colors.green.shade800,
                                height: 1.4,
                              ),
                            ),
                          ),
                        ],
                        if (cons.isNotEmpty) ...[
                          const SizedBox(height: 4),
                          ...cons.map(
                                (c) => Text(
                              '⚠️ $c',
                              style: TextStyle(
                                fontFamily: OnDemandUI.fontFamily,
                                fontSize: 11.8,
                                color: Colors.red.shade700,
                                height: 1.4,
                              ),
                            ),
                          ),
                        ],
                      ],
                    ),
                  );
                }),
                if (videoScript.isNotEmpty) ...[
                  const SizedBox(height: 6),
                  Container(
                    padding: const EdgeInsets.all(14),
                    decoration: BoxDecoration(
                      color: const Color(0xFFFFF8EE),
                      borderRadius: BorderRadius.circular(14),
                      border: Border.all(
                        color: OnDemandUI.brandOrange,
                        width: 1.4,
                      ),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            Text(
                              context.tr(
                                '🎬 سكريبت فيديو الريفيو الجاهز',
                                '🎬 Ready Review Video Script',
                              ),
                              style: const TextStyle(
                                fontFamily: OnDemandUI.fontFamily,
                                fontSize: 13.5,
                                fontWeight: FontWeight.bold,
                                color: OnDemandUI.brandNavy,
                              ),
                            ),
                            TextButton.icon(
                              onPressed: () => _copyText(
                                videoScript,
                                context.tr(
                                  'تم نسخ سكريبت الفيديو بنجاح',
                                  'Video script copied',
                                ),
                              ),
                              icon: const Icon(Icons.copy_rounded, size: 16),
                              label: Text(
                                context.tr('نسخ السكريبت', 'Copy Script'),
                                style: const TextStyle(
                                  fontFamily: OnDemandUI.fontFamily,
                                  fontSize: 11.5,
                                  fontWeight: FontWeight.bold,
                                ),
                              ),
                            ),
                          ],
                        ),
                        const Divider(height: 14),
                        SelectableText(
                          videoScript,
                          style: const TextStyle(
                            fontFamily: OnDemandUI.fontFamily,
                            fontSize: 12.5,
                            color: OnDemandUI.brandNavy,
                            height: 1.65,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
        Container(
          padding: const EdgeInsets.fromLTRB(14, 10, 14, 14),
          decoration: const BoxDecoration(
            color: Colors.white,
            border: Border(top: BorderSide(color: OnDemandUI.lightBorder)),
          ),
          child: SafeArea(
            top: false,
            child: Row(
              children: [
                Expanded(
                  child: OutlinedButton.icon(
                    onPressed: () => setState(() => _comparisonResult = null),
                    style: OutlinedButton.styleFrom(
                      foregroundColor: OnDemandUI.brandNavy,
                      side: const BorderSide(color: OnDemandUI.lightBorder),
                      padding: const EdgeInsets.symmetric(vertical: 12),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(12),
                      ),
                    ),
                    icon: const Icon(Icons.refresh_rounded, size: 18),
                    label: Text(
                      context.tr('مقارنة أخرى', 'New Compare'),
                      style: const TextStyle(
                        fontFamily: OnDemandUI.fontFamily,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  flex: 2,
                  child: ElevatedButton.icon(
                    onPressed: () => _copyText(
                      _buildFullCopyableReport(data, isArabic),
                      context.tr(
                        'تم نسخ تقرير المقارنة بالكامل',
                        'Full comparison report copied',
                      ),
                    ),
                    style: ElevatedButton.styleFrom(
                      backgroundColor: OnDemandUI.brandOrange,
                      foregroundColor: OnDemandUI.brandNavy,
                      elevation: 0,
                      padding: const EdgeInsets.symmetric(vertical: 12),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(12),
                      ),
                    ),
                    icon: const Icon(Icons.copy_all_rounded, size: 18),
                    label: Text(
                      context.tr('نسخ التقرير بالكامل', 'Copy Full Report'),
                      style: const TextStyle(
                        fontFamily: OnDemandUI.fontFamily,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }

  Widget _filterChip(String id, String label) {
    final active = _sourceFilter == id;
    return InkWell(
      onTap: () => setState(() => _sourceFilter = id),
      borderRadius: BorderRadius.circular(10),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 6),
        decoration: BoxDecoration(
          color: active ? OnDemandUI.brandNavy : Colors.white,
          borderRadius: BorderRadius.circular(10),
          border: Border.all(
            color: active ? OnDemandUI.brandOrange : OnDemandUI.lightBorder,
          ),
        ),
        child: Text(
          label,
          style: TextStyle(
            fontFamily: OnDemandUI.fontFamily,
            fontSize: 11.5,
            fontWeight: FontWeight.bold,
            color: active ? OnDemandUI.brandOrange : OnDemandUI.brandNavy,
          ),
        ),
      ),
    );
  }
}
