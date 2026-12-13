import 'dart:io';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:http/http.dart' as http;
import 'package:image_cropper/image_cropper.dart';
import 'package:image_picker/image_picker.dart';
import 'package:path_provider/path_provider.dart';
import 'package:ecommerce_core_app/core/localization/locale_cubit.dart';
import 'package:ecommerce_core_app/features/admin/services/google_image_service.dart';
import 'package:ecommerce_core_app/features/admin/ui/widgets/google_image_picker_dialog.dart';
import 'package:ecommerce_core_app/features/on_demand/core/on_demand_ui.dart';
import 'package:ecommerce_core_app/features/on_demand/data/models/on_demand_staging_model.dart';
import 'package:ecommerce_core_app/features/on_demand/data/models/on_demand_supplier_model.dart';
import 'package:ecommerce_core_app/features/on_demand/logic/on_demand_cubit.dart';
import 'package:ecommerce_core_app/features/on_demand/logic/on_demand_state.dart';
import 'package:ecommerce_core_app/features/purchases/services/purchase_service.dart';

class OnDemandStagingInboxScreen extends StatefulWidget {
  const OnDemandStagingInboxScreen({super.key});

  @override
  State<OnDemandStagingInboxScreen> createState() =>
      _OnDemandStagingInboxScreenState();
}

class _OnDemandStagingInboxScreenState
    extends State<OnDemandStagingInboxScreen> {
  final ImagePicker _picker = ImagePicker();
  final TextEditingController _searchController = TextEditingController();

  String _searchQuery = '';
  String _selectedFilter = 'all';
  int _lastHandledNonce = -1;

  bool _selectionMode = false;
  final Set<String> _selectedIds = {};

  /// كاش أصناف المخزون الفعلي لكشف التقاطع الفوري قبل الاعتماد
  List<PurchaseJsonMap> _ownedStockProducts = [];

  static final TextInputFormatter _decimalFormatter =
  FilteringTextInputFormatter.allow(RegExp(r'^\d*\.?\d{0,2}'));

  @override
  void initState() {
    super.initState();
    _lastHandledNonce = context.read<OnDemandCubit>().state.feedbackNonce;
    _loadOwnedStockProducts();
  }

  Future<void> _loadOwnedStockProducts() async {
    try {
      final snapshot =
      await FirebaseFirestore.instance.collection('products').get();
      if (!mounted) return;
      final List<PurchaseJsonMap> loaded = snapshot.docs.map((doc) {
        final PurchaseJsonMap data = PurchaseJsonMap.from(doc.data());
        data['id'] = doc.id;
        return data;
      }).toList();
      setState(() => _ownedStockProducts = loaded);
    } catch (e) {
      debugPrint('Failed loading stock products for overlap detection: $e');
    }
  }

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  void _disposeControllersSafely(List<TextEditingController> controllers) {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      for (final controller in controllers) {
        try {
          controller.dispose();
        } catch (_) {}
      }
    });
  }

  double _safeDouble(dynamic value) {
    if (value == null) return 0.0;
    if (value is num) return value.toDouble();
    return double.tryParse(value.toString().trim()) ?? 0.0;
  }

  int _safeInt(dynamic value) {
    if (value == null) return 0;
    if (value is num) return value.toInt();
    return int.tryParse(value.toString().trim()) ?? 0;
  }

  /// كشف التقاطع الفوري بين عنصر الاستيراد ومنتجات المخزون الفعلي (3 مستويات)
  ProductMatchResult? _findStockOverlapForValues({
    required String name,
    String brand = '',
    String modelNumber = '',
  }) {
    if (_ownedStockProducts.isEmpty) return null;
    if (name.trim().isEmpty && modelNumber.trim().isEmpty) return null;
    return PurchaseService.findProductMatch(
      existingProducts: _ownedStockProducts,
      name: name,
      brand: brand,
      modelNumber: modelNumber,
    );
  }

  ProductMatchResult? _findStockOverlap(OnDemandStagingItemModel item) {
    return _findStockOverlapForValues(
      name: item.selectedName,
      brand: item.brand,
      modelNumber: item.modelNumber,
    );
  }

  /// فحص فوري للاتصال بالإنترنت قبل أي عملية AI أو بحث أو رفع
  Future<bool> _ensureOnline(BuildContext hostContext) async {
    final bool online = await OnDemandUI.hasInternetConnection();
    if (!online && hostContext.mounted) {
      await OnDemandUI.showOfflineDialog(hostContext);
      return false;
    }
    return online;
  }

  String _cleanNum(double value) {
    return odRoundMoney(value)
        .toStringAsFixed(2)
        .replaceAll(RegExp(r'\.00$'), '');
  }

  String _formatCount(int value, bool isArabic) {
    final String raw = value.toString();
    if (!isArabic) return raw;
    const List<String> western = [
      '0',
      '1',
      '2',
      '3',
      '4',
      '5',
      '6',
      '7',
      '8',
      '9',
    ];
    const List<String> arabic = [
      '٠',
      '١',
      '٢',
      '٣',
      '٤',
      '٥',
      '٦',
      '٧',
      '٨',
      '٩',
    ];
    String output = raw;
    for (int i = 0; i < 10; i++) {
      output = output.replaceAll(western[i], arabic[i]);
    }
    return output;
  }

  List<String> _extractRealCleanImages(OnDemandStagingItemModel item) {
    final Set<String> sourceSet = item.allSourceImages.toSet();
    return item.cleanImages
        .map((url) => url.trim())
        .where((url) => url.isNotEmpty && !sourceSet.contains(url))
        .toList();
  }

  bool _hasCleanImage(OnDemandStagingItemModel item) =>
      _extractRealCleanImages(item).isNotEmpty;

  bool _isAiFailed(OnDemandStagingItemModel item) =>
      item.aiConfidenceScore <= 0.0 ||
          item.notes.trim().startsWith('فشل تحليل AI');

  /// ستايل حقل البحث ببرتقالي خفيف دائم لتمييز البحث بوضوح
  InputDecoration _softOrangeSearchDecoration(bool isArabic) {
    return InputDecoration(
      labelText: isArabic
          ? 'ابحث بالمنتج أو المورد أو الموديل...'
          : 'Search item, supplier, or model...',
      labelStyle: const TextStyle(
        fontFamily: OnDemandUI.fontFamily,
        color: OnDemandUI.brandNavy,
        fontSize: 12.5,
        fontWeight: FontWeight.w600,
      ),
      floatingLabelStyle: const TextStyle(
        fontFamily: OnDemandUI.fontFamily,
        color: OnDemandUI.brandNavy,
        fontSize: 13,
        fontWeight: FontWeight.bold,
      ),
      filled: true,
      fillColor: OnDemandUI.brandOrange.withValues(alpha: 0.08),
      prefixIcon: const Icon(
        Icons.search_rounded,
        color: OnDemandUI.brandOrange,
        size: 21,
      ),
      contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(14),
        borderSide: BorderSide(
          color: OnDemandUI.brandOrange.withValues(alpha: 0.55),
          width: 1.2,
        ),
      ),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(14),
        borderSide: BorderSide(
          color: OnDemandUI.brandOrange.withValues(alpha: 0.55),
          width: 1.2,
        ),
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(14),
        borderSide: const BorderSide(
          color: OnDemandUI.brandOrange,
          width: 1.8,
        ),
      ),
    );
  }

  /// بناء استعلام بحث جوجل دقيق يجمع اسم المنتج + الماركة + الموديل بدون تكرار
  String _buildGoogleSearchQuery({
    required String name,
    required String brand,
    required String model,
    required String subCategory,
  }) {
    final List<String> parts = [];
    void addUnique(String raw) {
      final String clean = raw.trim();
      if (clean.isEmpty) return;
      final String joined = parts.join(' ').toLowerCase();
      if (!joined.contains(clean.toLowerCase())) {
        parts.add(clean);
      }
    }

    addUnique(name);
    addUnique(brand);
    addUnique(model);
    if (parts.isEmpty && subCategory.trim() != 'Uncategorized') {
      addUnique(subCategory);
    }
    return parts.join(' ').trim();
  }

  /// بانر كاشف التقاطع مع المخزون (يعرض الكمية والتكلفة مقارنة بجملة المورد)
  Widget _buildStockOverlapBanner({
    required ProductMatchResult overlap,
    required double supplierWholesale,
    required bool isArabic,
  }) {
    final PurchaseJsonMap stockProduct = overlap.product;
    final String stockName = (stockProduct['name'] ?? '').toString();
    final int stockQuantity = _safeInt(stockProduct['stockQuantity']);
    final double stockCost = _safeDouble(stockProduct['costPrice']);
    final double stockSell = _safeDouble(stockProduct['price']);

    String costComparison = '';
    if (supplierWholesale > 0 && stockCost > 0) {
      if (supplierWholesale < stockCost) {
        costComparison = isArabic
            ? ' • المورد أرخص بـ ${OnDemandUI.formatMoney(context, stockCost - supplierWholesale)}'
            : ' • Supplier cheaper by ${OnDemandUI.formatMoney(context, stockCost - supplierWholesale)}';
      } else if (supplierWholesale > stockCost) {
        costComparison = isArabic
            ? ' • المخزون أرخص بـ ${OnDemandUI.formatMoney(context, supplierWholesale - stockCost)}'
            : ' • Stock cheaper by ${OnDemandUI.formatMoney(context, supplierWholesale - stockCost)}';
      }
    }

    return Container(
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: Colors.amber.shade50,
        borderRadius: BorderRadius.circular(11),
        border: Border.all(
          color: OnDemandUI.brandOrange,
          width: 1.4,
        ),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Icon(
            Icons.compare_arrows_rounded,
            color: OnDemandUI.brandNavy,
            size: 20,
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  isArabic
                      ? 'تقاطع مع المخزون الفعلي (${overlap.reasonAr})'
                      : 'Owned Stock Overlap (${overlap.reasonEn})',
                  style: const TextStyle(
                    fontFamily: OnDemandUI.fontFamily,
                    color: OnDemandUI.brandNavy,
                    fontSize: 11.5,
                    fontWeight: FontWeight.bold,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  isArabic
                      ? 'مسجل بالمخزون: "$stockName" • متاح: ${_formatCount(stockQuantity, isArabic)} قطعة • تكلفة: ${OnDemandUI.formatMoney(context, stockCost)} • بيع: ${OnDemandUI.formatMoney(context, stockSell)}$costComparison'
                      : 'In stock: "$stockName" • Qty: $stockQuantity • Cost: ${OnDemandUI.formatMoney(context, stockCost)} • Sell: ${OnDemandUI.formatMoney(context, stockSell)}$costComparison',
                  style: const TextStyle(
                    fontFamily: OnDemandUI.fontFamily,
                    color: OnDemandUI.brandNavy,
                    fontSize: 11,
                    height: 1.4,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  /// بوابة تأكيد الأدمن قبل النشر (تجمع تنبيه التقاطع مع المخزون + هامش الربح + الصورة النظيفة)
  Future<bool> _confirmPrePublishChecks({
    required BuildContext hostContext,
    required bool hasCleanImage,
    required double wholesalePrice,
    required double sellingPrice,
    ProductMatchResult? stockOverlap,
  }) async {
    FocusManager.instance.primaryFocus?.unfocus();
    final bool isArabic = context.isArabicRead;
    final bool hasLossOrZeroMargin =
        wholesalePrice > 0 && sellingPrice > 0 && sellingPrice <= wholesalePrice;

    if (hasCleanImage && stockOverlap == null && !hasLossOrZeroMargin) {
      return true;
    }

    final bool? confirmed = await OnDemandUI.showDarkModal<bool>(
      context: hostContext,
      isLight: true,
      title: isArabic ? 'فحص قبل الاعتماد والنشر' : 'Pre-Publish Gate',
      maxHeightFactor: 0.65,
      builder: (modalContext) {
        return Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (stockOverlap != null) ...[
              _buildStockOverlapBanner(
                overlap: stockOverlap,
                supplierWholesale: wholesalePrice,
                isArabic: isArabic,
              ),
              const SizedBox(height: 10),
            ],
            if (hasLossOrZeroMargin) ...[
              Container(
                padding: const EdgeInsets.all(11),
                decoration: BoxDecoration(
                  color: Colors.red.shade50,
                  borderRadius: BorderRadius.circular(11),
                  border: Border.all(color: Colors.red.shade400),
                ),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Icon(
                      Icons.error_outline_rounded,
                      color: Colors.red.shade700,
                      size: 20,
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        isArabic
                            ? 'تنبيه هامش الربح: سعر البيع (${OnDemandUI.formatMoney(context, sellingPrice)}) أقل من أو يساوي سعر الجملة (${OnDemandUI.formatMoney(context, wholesalePrice)}).'
                            : 'Margin Alert: Selling price is <= wholesale price.',
                        style: TextStyle(
                          fontFamily: OnDemandUI.fontFamily,
                          color: Colors.red.shade900,
                          fontSize: 12,
                          fontWeight: FontWeight.bold,
                          height: 1.4,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 10),
            ],
            if (!hasCleanImage) ...[
              Container(
                padding: const EdgeInsets.all(11),
                decoration: BoxDecoration(
                  color: OnDemandUI.lightCard,
                  borderRadius: BorderRadius.circular(11),
                  border: Border.all(color: OnDemandUI.brandOrange),
                ),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Icon(
                      Icons.warning_amber_rounded,
                      color: OnDemandUI.brandOrange,
                      size: 20,
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        isArabic
                            ? 'لم يتم اختيار صورة نظيفة بعد. النشر الآن سيعرض صورة المورد.'
                            : 'No clean image yet. Publishing will use the supplier photo.',
                        style: const TextStyle(
                          fontFamily: OnDemandUI.fontFamily,
                          color: OnDemandUI.brandNavy,
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                          height: 1.4,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ],
            const SizedBox(height: 16),
            Row(
              children: [
                Expanded(
                  child: OutlinedButton(
                    onPressed: () => Navigator.of(modalContext).pop(false),
                    style: OutlinedButton.styleFrom(
                      backgroundColor: OnDemandUI.lightCard,
                      foregroundColor: OnDemandUI.brandNavy,
                      side: const BorderSide(color: OnDemandUI.lightBorder),
                      padding: const EdgeInsets.symmetric(vertical: 11),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(11),
                      ),
                    ),
                    child: Text(
                      isArabic ? 'مراجعة وتعديل' : 'Review',
                      style: const TextStyle(
                        fontFamily: OnDemandUI.fontFamily,
                        fontWeight: FontWeight.bold,
                        fontSize: 12,
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: ElevatedButton(
                    onPressed: () => Navigator.of(modalContext).pop(true),
                    style: ElevatedButton.styleFrom(
                      backgroundColor: OnDemandUI.brandOrange,
                      foregroundColor: OnDemandUI.brandNavy,
                      elevation: 0,
                      padding: const EdgeInsets.symmetric(vertical: 11),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(11),
                      ),
                    ),
                    child: Text(
                      isArabic ? 'نشر بموافقتي' : 'Publish Anyway',
                      style: const TextStyle(
                        fontFamily: OnDemandUI.fontFamily,
                        fontWeight: FontWeight.bold,
                        fontSize: 12,
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ],
        );
      },
    );

    return confirmed == true;
  }

  /// بطاقة التحليل والبحث في منتصف الشاشة (أبيض فاتح + كحلي وبرتقالي)
  Widget _buildCenterLoadingOverlay(OnDemandState state, bool isArabic) {
    final bool hasBatch = state.batchTotal > 0;
    final double? progress = hasBatch
        ? (state.batchCurrent / state.batchTotal).clamp(0.0, 1.0)
        : null;
    final String message = state.busyMessage.trim().isNotEmpty
        ? state.busyMessage.trim()
        : (isArabic ? 'جاري البحث والتحليل...' : 'Searching & Analyzing...');

    return Positioned.fill(
      child: Container(
        color: OnDemandUI.brandNavy.withValues(alpha: 0.52),
        alignment: Alignment.center,
        padding: const EdgeInsets.symmetric(horizontal: 28),
        child: Container(
          width: double.infinity,
          constraints: const BoxConstraints(maxWidth: 340),
          padding: const EdgeInsets.all(22),
          decoration: BoxDecoration(
            color: OnDemandUI.lightCard,
            borderRadius: BorderRadius.circular(20),
            border: Border.all(
              color: OnDemandUI.brandOrange,
              width: 1.8,
            ),
            boxShadow: [
              BoxShadow(
                color: Colors.black.withValues(alpha: 0.28),
                blurRadius: 22,
                offset: const Offset(0, 8),
              ),
            ],
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 58,
                height: 58,
                padding: const EdgeInsets.all(11),
                decoration: BoxDecoration(
                  color: OnDemandUI.brandNavy,
                  shape: BoxShape.circle,
                  border: Border.all(
                    color: OnDemandUI.brandOrange,
                    width: 1.5,
                  ),
                ),
                child: const CircularProgressIndicator(
                  strokeWidth: 3,
                  color: OnDemandUI.brandOrange,
                ),
              ),
              const SizedBox(height: 14),
              Text(
                isArabic ? 'جاري التحليل والبحث' : 'AI Processing',
                textAlign: TextAlign.center,
                style: const TextStyle(
                  fontFamily: OnDemandUI.fontFamily,
                  color: OnDemandUI.brandNavy,
                  fontSize: 15.5,
                  fontWeight: FontWeight.bold,
                ),
              ),
              const SizedBox(height: 6),
              Text(
                message,
                textAlign: TextAlign.center,
                style: const TextStyle(
                  fontFamily: OnDemandUI.fontFamily,
                  color: OnDemandUI.lightMutedText,
                  fontSize: 12.5,
                  fontWeight: FontWeight.w600,
                  height: 1.4,
                ),
              ),
              if (hasBatch) ...[
                const SizedBox(height: 12),
                Text(
                  isArabic
                      ? '${_formatCount(state.batchCurrent, isArabic)} / ${_formatCount(state.batchTotal, isArabic)}'
                      : '${state.batchCurrent} / ${state.batchTotal}',
                  style: const TextStyle(
                    fontFamily: OnDemandUI.fontFamily,
                    color: OnDemandUI.brandNavy,
                    fontSize: 12.5,
                    fontWeight: FontWeight.bold,
                  ),
                ),
                const SizedBox(height: 6),
                ClipRRect(
                  borderRadius: BorderRadius.circular(6),
                  child: LinearProgressIndicator(
                    value: progress,
                    minHeight: 7,
                    backgroundColor: OnDemandUI.lightBg,
                    color: OnDemandUI.brandOrange,
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _openImageZoomDialog(
      String imageUrl, {
        String? caption,
        bool isLocalFile = false,
      }) async {
    if (imageUrl.trim().isEmpty) return;
    FocusManager.instance.primaryFocus?.unfocus();
    final TextDirection direction = Directionality.of(context);

    await showDialog<void>(
      context: context,
      barrierColor: Colors.black.withValues(alpha: 0.88),
      builder: (dialogContext) {
        return Directionality(
          textDirection: direction,
          child: Dialog(
            backgroundColor: Colors.transparent,
            insetPadding: const EdgeInsets.all(14),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Row(
                  children: [
                    if (caption != null && caption.isNotEmpty)
                      Expanded(
                        child: Text(
                          caption,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontFamily: OnDemandUI.fontFamily,
                            color: Colors.white,
                            fontSize: 13,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                      )
                    else
                      const Spacer(),
                    IconButton(
                      onPressed: () => Navigator.of(dialogContext).pop(),
                      style: IconButton.styleFrom(
                        backgroundColor: OnDemandUI.brandNavy,
                        foregroundColor: OnDemandUI.brandOrange,
                      ),
                      icon: const Icon(Icons.close_rounded),
                    ),
                  ],
                ),
                const SizedBox(height: 6),
                Flexible(
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(14),
                    child: Container(
                      color: OnDemandUI.lightCard,
                      constraints: BoxConstraints(
                        maxHeight:
                        MediaQuery.of(dialogContext).size.height * 0.72,
                      ),
                      child: InteractiveViewer(
                        minScale: 0.8,
                        maxScale: 5.0,
                        child: isLocalFile
                            ? Image.file(
                          File(imageUrl),
                          fit: BoxFit.contain,
                          errorBuilder: (_, _, _) => const SizedBox(
                            height: 220,
                            child: Center(
                              child: Icon(
                                Icons.broken_image_rounded,
                                color: OnDemandUI.lightMutedText,
                                size: 48,
                              ),
                            ),
                          ),
                        )
                            : Image.network(
                          imageUrl,
                          fit: BoxFit.contain,
                          loadingBuilder: (_, child, progress) {
                            if (progress == null) return child;
                            return const SizedBox(
                              height: 220,
                              child: Center(
                                child: CircularProgressIndicator(
                                  color: OnDemandUI.brandOrange,
                                ),
                              ),
                            );
                          },
                          errorBuilder: (_, _, _) => const SizedBox(
                            height: 220,
                            child: Center(
                              child: Icon(
                                Icons.broken_image_rounded,
                                color: OnDemandUI.lightMutedText,
                                size: 48,
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  /// نافذة تقرير آخر دفعة بالخلفية البيضاء الفاتحة والهوية الكحلي والبرتقالي
  Future<void> _openLastBatchReportModal() async {
    FocusManager.instance.primaryFocus?.unfocus();
    final bool isArabic = context.isArabicRead;
    final OnDemandCubit cubit = context.read<OnDemandCubit>();

    await OnDemandUI.showDarkModal<void>(
      context: context,
      isLight: true,
      title: isArabic ? 'تقرير آخر دفعة' : 'Last Batch Report',
      maxHeightFactor: 0.86,
      builder: (modalContext) {
        return BlocBuilder<OnDemandCubit, OnDemandState>(
          bloc: cubit,
          builder: (_, currentState) {
            final summary = currentState.lastBatchSummary;
            if (summary == null) {
              return Padding(
                padding: const EdgeInsets.symmetric(vertical: 20),
                child: Text(
                  isArabic ? 'لا يوجد تقرير دفعة' : 'No batch report',
                  textAlign: TextAlign.center,
                  style: const TextStyle(
                    fontFamily: OnDemandUI.fontFamily,
                    color: OnDemandUI.lightMutedText,
                  ),
                ),
              );
            }

            return Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: OnDemandUI.lightCard,
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(color: OnDemandUI.lightBorder),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        isArabic
                            ? 'المورد: ${summary.supplierName}${summary.isMultiAngleMode ? ' • زوايا متعددة' : ''}'
                            : 'Supplier: ${summary.supplierName}',
                        style: const TextStyle(
                          fontFamily: OnDemandUI.fontFamily,
                          color: OnDemandUI.brandNavy,
                          fontSize: 13,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                      const SizedBox(height: 8),
                      Wrap(
                        spacing: 8,
                        runSpacing: 6,
                        children: [
                          _badge(
                            isArabic
                                ? 'المستلم: ${_formatCount(summary.totalReceived, isArabic)}'
                                : 'Received: ${summary.totalReceived}',
                          ),
                          _badge(
                            isArabic
                                ? 'المضاف: ${_formatCount(summary.createdItems.length, isArabic)}'
                                : 'Added: ${summary.createdItems.length}',
                            filled: true,
                          ),
                          _badge(
                            isArabic
                                ? 'المكرر: ${_formatCount(summary.skippedDuplicatesCount, isArabic)}'
                                : 'Dup: ${summary.skippedDuplicatesCount}',
                          ),
                          if (summary.aiFailedCount > 0)
                            _badge(
                              isArabic
                                  ? 'فشل AI: ${_formatCount(summary.aiFailedCount, isArabic)}'
                                  : 'AI Failed: ${summary.aiFailedCount}',
                            ),
                          if (summary.uploadFailedCount > 0)
                            _badge(
                              isArabic
                                  ? 'فشل رفع: ${_formatCount(summary.uploadFailedCount, isArabic)}'
                                  : 'Upload Failed: ${summary.uploadFailedCount}',
                            ),
                        ],
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 12),
                if (summary.skippedDuplicates.isEmpty)
                  Container(
                    padding: const EdgeInsets.all(14),
                    decoration: BoxDecoration(
                      color: OnDemandUI.lightCard,
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(color: OnDemandUI.brandOrange),
                    ),
                    child: Text(
                      isArabic
                          ? 'لا توجد صور مكررة متبقية'
                          : 'No remaining duplicates',
                      textAlign: TextAlign.center,
                      style: const TextStyle(
                        fontFamily: OnDemandUI.fontFamily,
                        color: OnDemandUI.brandNavy,
                        fontSize: 12.5,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                  )
                else ...[
                  Text(
                    isArabic
                        ? 'الصور المكررة المتخطّاة (${_formatCount(summary.skippedDuplicates.length, isArabic)}):'
                        : 'Skipped Duplicates (${summary.skippedDuplicates.length}):',
                    style: const TextStyle(
                      fontFamily: OnDemandUI.fontFamily,
                      color: OnDemandUI.brandNavy,
                      fontSize: 12.5,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                  const SizedBox(height: 8),
                  ...summary.skippedDuplicates.asMap().entries.map((mapEntry) {
                    final int itemOrder = mapEntry.key + 1;
                    final duplicateItem = mapEntry.value;
                    final bool localExists =
                        duplicateItem.localFilePath.isNotEmpty &&
                            File(duplicateItem.localFilePath).existsSync();

                    return Container(
                      margin: const EdgeInsets.only(bottom: 10),
                      padding: const EdgeInsets.all(10),
                      decoration: BoxDecoration(
                        color: OnDemandUI.lightCard,
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(
                          color: OnDemandUI.brandOrange.withValues(alpha: 0.7),
                        ),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Row(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              GestureDetector(
                                onTap: localExists
                                    ? () => _openImageZoomDialog(
                                  duplicateItem.localFilePath,
                                  caption: isArabic
                                      ? 'مكرر ${_formatCount(itemOrder, isArabic)}'
                                      : 'Duplicate $itemOrder',
                                  isLocalFile: true,
                                )
                                    : null,
                                child: ClipRRect(
                                  borderRadius: BorderRadius.circular(10),
                                  child: localExists
                                      ? Image.file(
                                    File(duplicateItem.localFilePath),
                                    width: 62,
                                    height: 62,
                                    fit: BoxFit.cover,
                                    errorBuilder: (_, _, _) =>
                                        _imgFallback(size: 62),
                                  )
                                      : _imgFallback(size: 62),
                                ),
                              ),
                              const SizedBox(width: 10),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      '${_formatCount(itemOrder, isArabic)} - ${duplicateItem.reason}',
                                      style: const TextStyle(
                                        fontFamily: OnDemandUI.fontFamily,
                                        color: OnDemandUI.brandNavy,
                                        fontSize: 12,
                                        fontWeight: FontWeight.bold,
                                      ),
                                    ),
                                    const SizedBox(height: 4),
                                    Text(
                                      isArabic
                                          ? 'مطابق مع: ${duplicateItem.matchedItemName.isNotEmpty ? duplicateItem.matchedItemName : 'عنصر بالصندوق'}'
                                          : 'Matched: ${duplicateItem.matchedItemName}',
                                      maxLines: 2,
                                      overflow: TextOverflow.ellipsis,
                                      style: const TextStyle(
                                        fontFamily: OnDemandUI.fontFamily,
                                        color: OnDemandUI.lightMutedText,
                                        fontSize: 11.5,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                              if (duplicateItem.matchedImageUrl.isNotEmpty) ...[
                                const SizedBox(width: 8),
                                GestureDetector(
                                  onTap: () => _openImageZoomDialog(
                                    duplicateItem.matchedImageUrl,
                                    caption: duplicateItem.matchedItemName,
                                  ),
                                  child: ClipRRect(
                                    borderRadius: BorderRadius.circular(8),
                                    child: Image.network(
                                      duplicateItem.matchedImageUrl,
                                      width: 48,
                                      height: 48,
                                      fit: BoxFit.cover,
                                      errorBuilder: (_, _, _) =>
                                          _imgFallback(size: 48),
                                    ),
                                  ),
                                ),
                              ],
                            ],
                          ),
                          if (localExists) ...[
                            const SizedBox(height: 8),
                            SizedBox(
                              height: 36,
                              child: ElevatedButton.icon(
                                onPressed: currentState.isBusy
                                    ? null
                                    : () async {
                                  if (!await _ensureOnline(
                                    modalContext,
                                  )) {
                                    return;
                                  }
                                  await cubit.forceImportSkippedDuplicate(
                                    duplicateItem,
                                  );
                                },
                                style: ElevatedButton.styleFrom(
                                  backgroundColor: OnDemandUI.brandNavy,
                                  foregroundColor: OnDemandUI.brandOrange,
                                  elevation: 0,
                                  shape: RoundedRectangleBorder(
                                    borderRadius: BorderRadius.circular(9),
                                  ),
                                ),
                                icon: const Icon(
                                  Icons.add_photo_alternate_rounded,
                                  size: 16,
                                ),
                                label: Text(
                                  isArabic
                                      ? 'استيراد رغم التكرار'
                                      : 'Force Import',
                                  style: const TextStyle(
                                    fontFamily: OnDemandUI.fontFamily,
                                    fontSize: 11.5,
                                    fontWeight: FontWeight.bold,
                                  ),
                                ),
                              ),
                            ),
                          ],
                        ],
                      ),
                    );
                  }),
                ],
              ],
            );
          },
        );
      },
    );
  }

  /// نافذة دمج عدة كروت لنفس المنتج (زوايا مختلفة) داخل كارت أساسي واحد
  Future<void> _handleMergeSelectedAsOneProduct(
      List<OnDemandStagingItemModel> items,
      ) async {
    if (items.length < 2) return;
    FocusManager.instance.primaryFocus?.unfocus();
    final bool isArabic = context.isArabicRead;
    final OnDemandCubit cubit = context.read<OnDemandCubit>();

    OnDemandStagingItemModel primary = items.first;
    for (final candidate in items) {
      final double scoreCandidate = (candidate.modelNumber.isNotEmpty ? 2 : 0) +
          (candidate.extractedWholesalePrice > 0 ? 2 : 0) +
          candidate.aiConfidenceScore;
      final double scorePrimary = (primary.modelNumber.isNotEmpty ? 2 : 0) +
          (primary.extractedWholesalePrice > 0 ? 2 : 0) +
          primary.aiConfidenceScore;
      if (scoreCandidate > scorePrimary) {
        primary = candidate;
      }
    }

    String selectedPrimaryId = primary.id;
    bool reanalyzeWithAi = true;

    final bool? confirmed = await OnDemandUI.showDarkModal<bool>(
      context: context,
      isLight: true,
      title: isArabic
          ? 'دمج ${_formatCount(items.length, isArabic)} كروت في منتج واحد'
          : 'Merge ${items.length} Cards',
      maxHeightFactor: 0.78,
      builder: (modalContext) {
        return StatefulBuilder(
          builder: (_, setModalState) {
            return Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  isArabic
                      ? 'اختر الكارت الأساسي لضم باقي الصور كزوايا داخله:'
                      : 'Choose primary card to combine extra angles:',
                  style: const TextStyle(
                    fontFamily: OnDemandUI.fontFamily,
                    color: OnDemandUI.lightMutedText,
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const SizedBox(height: 10),
                ...items.map((item) {
                  final bool isChosen = item.id == selectedPrimaryId;
                  return GestureDetector(
                    onTap: () =>
                        setModalState(() => selectedPrimaryId = item.id),
                    child: Container(
                      margin: const EdgeInsets.only(bottom: 8),
                      padding: const EdgeInsets.all(10),
                      decoration: BoxDecoration(
                        color: isChosen
                            ? OnDemandUI.brandOrange.withValues(alpha: 0.12)
                            : OnDemandUI.lightCard,
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(
                          color: isChosen
                              ? OnDemandUI.brandOrange
                              : OnDemandUI.lightBorder,
                          width: isChosen ? 1.6 : 1,
                        ),
                      ),
                      child: Row(
                        children: [
                          Icon(
                            isChosen
                                ? Icons.radio_button_checked_rounded
                                : Icons.radio_button_off_rounded,
                            color: isChosen
                                ? OnDemandUI.brandOrange
                                : OnDemandUI.lightMutedText,
                            size: 20,
                          ),
                          const SizedBox(width: 8),
                          ClipRRect(
                            borderRadius: BorderRadius.circular(8),
                            child: item.sourceImageUrl.isNotEmpty
                                ? Image.network(
                              item.sourceImageUrl,
                              width: 44,
                              height: 44,
                              fit: BoxFit.cover,
                              errorBuilder: (_, _, _) =>
                                  _imgFallback(size: 44),
                            )
                                : _imgFallback(size: 44),
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  item.selectedName,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(
                                    fontFamily: OnDemandUI.fontFamily,
                                    color: OnDemandUI.brandNavy,
                                    fontSize: 12.5,
                                    fontWeight: FontWeight.bold,
                                  ),
                                ),
                                const SizedBox(height: 2),
                                Text(
                                  '${item.brand} ${item.modelNumber} • ${OnDemandUI.formatMoney(context, item.extractedWholesalePrice)}',
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(
                                    fontFamily: OnDemandUI.fontFamily,
                                    color: OnDemandUI.lightMutedText,
                                    fontSize: 11,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                  );
                }),
                const SizedBox(height: 6),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 6,
                  ),
                  decoration: BoxDecoration(
                    color: OnDemandUI.lightCard,
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(color: OnDemandUI.lightBorder),
                  ),
                  child: Row(
                    children: [
                      const Icon(
                        Icons.auto_awesome_rounded,
                        color: OnDemandUI.brandOrange,
                        size: 18,
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          isArabic
                              ? 'إعادة تحليل كل الزوايا بالـ AI'
                              : 'Re-analyze angles with AI',
                          style: const TextStyle(
                            fontFamily: OnDemandUI.fontFamily,
                            color: OnDemandUI.brandNavy,
                            fontSize: 11.5,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                      ),
                      Switch.adaptive(
                        value: reanalyzeWithAi,
                        activeTrackColor: OnDemandUI.brandOrange,
                        onChanged: (value) =>
                            setModalState(() => reanalyzeWithAi = value),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 14),
                Row(
                  children: [
                    Expanded(
                      child: OutlinedButton(
                        onPressed: () => Navigator.of(modalContext).pop(false),
                        style: OutlinedButton.styleFrom(
                          backgroundColor: OnDemandUI.lightCard,
                          foregroundColor: OnDemandUI.brandNavy,
                          side: const BorderSide(color: OnDemandUI.lightBorder),
                          padding: const EdgeInsets.symmetric(vertical: 11),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(11),
                          ),
                        ),
                        child: Text(
                          isArabic ? 'إلغاء' : 'Cancel',
                          style: const TextStyle(
                            fontFamily: OnDemandUI.fontFamily,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: ElevatedButton.icon(
                        onPressed: () => Navigator.of(modalContext).pop(true),
                        style: ElevatedButton.styleFrom(
                          backgroundColor: OnDemandUI.brandOrange,
                          foregroundColor: OnDemandUI.brandNavy,
                          elevation: 0,
                          padding: const EdgeInsets.symmetric(vertical: 11),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(11),
                          ),
                        ),
                        icon: const Icon(Icons.layers_rounded, size: 18),
                        label: Text(
                          isArabic ? 'تأكيد الدمج' : 'Confirm Merge',
                          style: const TextStyle(
                            fontFamily: OnDemandUI.fontFamily,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ],
            );
          },
        );
      },
    );

    if (confirmed == true && mounted) {
      if (reanalyzeWithAi && !await _ensureOnline(context)) return;
      final OnDemandStagingItemModel chosenPrimary = items.firstWhere(
            (item) => item.id == selectedPrimaryId,
        orElse: () => items.first,
      );
      final bool ok = await cubit.mergeSelectedStagingItemsIntoOne(
        primaryItem: chosenPrimary,
        secondaryItems: items,
        reanalyzeWithAi: reanalyzeWithAi,
      );
      if (ok && mounted) {
        setState(() {
          _selectionMode = false;
          _selectedIds.clear();
        });
      }
    }
  }

  Future<String?> _cropSupplierImageAndUpload(String sourceImageUrl) async {
    FocusManager.instance.primaryFocus?.unfocus();
    final bool isArabic = context.isArabicRead;
    File? tempFile;
    try {
      final Uri? uri = Uri.tryParse(sourceImageUrl.trim());
      if (uri == null) {
        throw Exception('رابط صورة المصدر غير صالح');
      }

      final http.Response response = await http
          .get(uri, headers: GoogleImageService.browserHeaders)
          .timeout(const Duration(seconds: 25));
      if (response.statusCode != 200 || response.bodyBytes.isEmpty) {
        throw Exception('تعذر تحميل صورة المصدر (${response.statusCode})');
      }

      final Directory tempDir = await getTemporaryDirectory();
      tempFile = File(
        '${tempDir.path}/od_crop_src_${DateTime.now().millisecondsSinceEpoch}.jpg',
      );
      await tempFile.writeAsBytes(response.bodyBytes);

      final CroppedFile? cropped = await ImageCropper().cropImage(
        sourcePath: tempFile.path,
        uiSettings: [
          AndroidUiSettings(
            toolbarTitle: isArabic ? 'قص لوجو المورد' : 'Crop Supplier Logo',
            toolbarColor: OnDemandUI.brandNavy,
            toolbarWidgetColor: Colors.white,
            activeControlsWidgetColor: OnDemandUI.brandOrange,
            lockAspectRatio: false,
          ),
          IOSUiSettings(
            title: isArabic ? 'قص لوجو المورد' : 'Crop Supplier Logo',
          ),
        ],
      );

      if (cropped == null) return null;

      return GoogleImageService.uploadCompressedImageFile(
        File(cropped.path),
        folder: 'products_images',
        prefix: 'cropped',
      );
    } finally {
      FocusManager.instance.primaryFocus?.unfocus();
      if (tempFile != null && tempFile.existsSync()) {
        try {
          tempFile.deleteSync();
        } catch (_) {}
      }
    }
  }

  Future<void> _startBatchUploadFlow() async {
    FocusManager.instance.primaryFocus?.unfocus();
    if (!await _ensureOnline(context)) return;
    if (!mounted) return;

    final bool isArabic = context.isArabicRead;
    final OnDemandCubit cubit = context.read<OnDemandCubit>();
    final List<OnDemandSupplierModel> suppliers = cubit.state.suppliers
        .where((supplier) => supplier.isActive && !supplier.isArchived)
        .toList();

    if (suppliers.isEmpty) {
      await OnDemandUI.showStatusDialog(
        context: context,
        title: isArabic ? 'تنبيه' : 'Notice',
        message: isArabic
            ? 'أضف مورداً نشطاً أولاً'
            : 'Add an active supplier first',
        isError: true,
      );
      return;
    }

    OnDemandSupplierModel? chosenSupplier =
    suppliers.length == 1 ? suppliers.first : null;

    if (chosenSupplier == null) {
      chosenSupplier =
      await OnDemandUI.showOptionPickerModal<OnDemandSupplierModel>(
        context: context,
        isLight: true,
        title: isArabic ? 'اختر المورد' : 'Select Supplier',
        options: suppliers
            .map(
              (supplier) => OnDemandPickerOption(
            value: supplier,
            label: supplier.name,
            subtitle: supplier.pickupArea.isNotEmpty
                ? supplier.pickupArea
                : null,
            icon: Icons.storefront_rounded,
          ),
        )
            .toList(),
      );
    }

    if (chosenSupplier == null || !mounted) return;
    final OnDemandSupplierModel selectedSupplier = chosenSupplier;

    final String? sourceChoice = await OnDemandUI.showOptionPickerModal<String>(
      context: context,
      isLight: true,
      title: isArabic ? 'طريقة إدخال الصور' : 'Select Source',
      options: [
        OnDemandPickerOption(
          value: 'gallery_multi',
          label: isArabic
              ? 'اختيار عدة صور من المعرض'
              : 'Pick Multiple from Gallery',
          icon: Icons.photo_library_rounded,
        ),
        OnDemandPickerOption(
          value: 'camera',
          label: isArabic ? 'تصوير بالكاميرا' : 'Capture with Camera',
          icon: Icons.camera_alt_rounded,
        ),
      ],
    );

    if (sourceChoice == null || !mounted) return;

    final List<File> files = [];
    try {
      if (sourceChoice == 'gallery_multi') {
        final List<XFile> pickedList = await _picker.pickMultiImage();
        for (final pickedFile in pickedList) {
          if (pickedFile.path.isNotEmpty) {
            files.add(File(pickedFile.path));
          }
        }
      } else {
        final XFile? shot =
        await _picker.pickImage(source: ImageSource.camera);
        if (shot != null && shot.path.isNotEmpty) {
          files.add(File(shot.path));
        }
      }
    } catch (e) {
      if (!mounted) return;
      final String cleanError =
      e.toString().replaceFirst(RegExp(r'^Exception:\s*'), '').trim();
      await OnDemandUI.showStatusDialog(
        context: context,
        title: isArabic ? 'تعذر قراءة الصور' : 'Pick Failed',
        message: cleanError,
        isError: true,
      );
      return;
    }

    if (files.isEmpty || !mounted) return;

    await Future.delayed(const Duration(milliseconds: 200));
    if (!mounted) return;

    final TextEditingController captionController = TextEditingController();
    bool isMultiAngleSingleProduct = false;
    final bool canUseMultiAngle = files.length > 1 && files.length <= 8;

    final bool? proceed = await OnDemandUI.showDarkModal<bool>(
      context: context,
      isLight: true,
      title: isArabic
          ? 'رفع ${_formatCount(files.length, isArabic)} صورة بالـ AI'
          : 'AI Batch (${files.length} images)',
      maxHeightFactor: 0.65,
      builder: (sheetContext) {
        return StatefulBuilder(
          builder: (_, setModalState) {
            return Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  isArabic
                      ? 'المورد: ${selectedSupplier.name}'
                      : 'Supplier: ${selectedSupplier.name}',
                  style: const TextStyle(
                    fontFamily: OnDemandUI.fontFamily,
                    color: OnDemandUI.brandNavy,
                    fontSize: 13,
                    fontWeight: FontWeight.bold,
                  ),
                ),
                const SizedBox(height: 10),
                if (files.length > 1) ...[
                  _uploadModeTile(
                    selected: !isMultiAngleSingleProduct,
                    icon: Icons.grid_view_rounded,
                    title: isArabic
                        ? 'كل صورة = منتج مستقل'
                        : 'Each Photo = Separate Item',
                    subtitle: isArabic
                        ? 'فحص التكرار وتحليل كل صورة لوحدها'
                        : 'Deduplicate and parse each photo',
                    onTap: () =>
                        setModalState(() => isMultiAngleSingleProduct = false),
                  ),
                  const SizedBox(height: 8),
                  _uploadModeTile(
                    selected: isMultiAngleSingleProduct,
                    enabled: canUseMultiAngle,
                    icon: Icons.burst_mode_rounded,
                    title: isArabic
                        ? 'كل الصور = منتج واحد (زوايا متعددة)'
                        : 'All Photos = One Product',
                    subtitle: canUseMultiAngle
                        ? (isArabic
                        ? 'دمج وش وظهر واستيكر في كارت واحد'
                        : 'Combine angles into one card')
                        : (isArabic
                        ? 'حد أقصى ٨ صور للمنتج الواحد'
                        : 'Max 8 photos per product'),
                    onTap: canUseMultiAngle
                        ? () => setModalState(
                          () => isMultiAngleSingleProduct = true,
                    )
                        : null,
                  ),
                  const SizedBox(height: 12),
                ],
                TextField(
                  controller: captionController,
                  style: const TextStyle(
                    fontFamily: OnDemandUI.fontFamily,
                    color: OnDemandUI.brandNavy,
                  ),
                  decoration: OnDemandUI.fieldDecoration(
                    isArabic ? 'تعليق اختياري' : 'Optional caption',
                    prefixIcon: Icons.text_fields_rounded,
                    isLight: true,
                  ),
                ),
                const SizedBox(height: 16),
                SizedBox(
                  height: 46,
                  child: ElevatedButton.icon(
                    onPressed: () => Navigator.of(sheetContext).pop(true),
                    style: ElevatedButton.styleFrom(
                      backgroundColor: OnDemandUI.brandOrange,
                      foregroundColor: OnDemandUI.brandNavy,
                      elevation: 0,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(12),
                      ),
                    ),
                    icon: const Icon(Icons.auto_awesome_rounded),
                    label: Text(
                      isMultiAngleSingleProduct
                          ? (isArabic ? 'دمج وتحليل' : 'Merge & Analyze')
                          : (isArabic ? 'بدء التحليل' : 'Start AI'),
                      style: const TextStyle(
                        fontFamily: OnDemandUI.fontFamily,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                  ),
                ),
              ],
            );
          },
        );
      },
    );

    FocusManager.instance.primaryFocus?.unfocus();
    final String caption = captionController.text.trim();
    _disposeControllersSafely([captionController]);

    if (proceed == true && mounted) {
      if (!await _ensureOnline(context)) return;
      await cubit.uploadCatalogBatch(
        imageFiles: files,
        supplier: selectedSupplier,
        rawCaption: caption,
        isMultiAngleSingleProduct: isMultiAngleSingleProduct,
      );
    }
  }

  Widget _uploadModeTile({
    required bool selected,
    bool enabled = true,
    required IconData icon,
    required String title,
    required String subtitle,
    VoidCallback? onTap,
  }) {
    return InkWell(
      onTap: enabled ? onTap : null,
      borderRadius: BorderRadius.circular(12),
      child: Opacity(
        opacity: enabled ? 1.0 : 0.45,
        child: Container(
          padding: const EdgeInsets.all(10),
          decoration: BoxDecoration(
            color: selected
                ? OnDemandUI.brandOrange.withValues(alpha: 0.14)
                : OnDemandUI.lightCard,
            borderRadius: BorderRadius.circular(12),
            border: Border.all(
              color: selected ? OnDemandUI.brandOrange : OnDemandUI.lightBorder,
              width: selected ? 1.6 : 1,
            ),
          ),
          child: Row(
            children: [
              Icon(
                icon,
                color: selected ? OnDemandUI.brandOrange : OnDemandUI.brandNavy,
                size: 22,
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      style: const TextStyle(
                        fontFamily: OnDemandUI.fontFamily,
                        color: OnDemandUI.brandNavy,
                        fontSize: 12.5,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      subtitle,
                      style: const TextStyle(
                        fontFamily: OnDemandUI.fontFamily,
                        color: OnDemandUI.lightMutedText,
                        fontSize: 11,
                      ),
                    ),
                  ],
                ),
              ),
              Icon(
                selected
                    ? Icons.check_circle_rounded
                    : Icons.radio_button_unchecked_rounded,
                color: selected
                    ? OnDemandUI.brandOrange
                    : OnDemandUI.lightMutedText,
                size: 20,
              ),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _handleQuickPublish(OnDemandStagingItemModel item) async {
    final OnDemandCubit cubit = context.read<OnDemandCubit>();
    final ProductMatchResult? stockOverlap = _findStockOverlap(item);

    final bool proceed = await _confirmPrePublishChecks(
      hostContext: context,
      hasCleanImage: _hasCleanImage(item),
      wholesalePrice: item.extractedWholesalePrice,
      sellingPrice: item.calculatedSellingPrice,
      stockOverlap: stockOverlap,
    );
    if (!proceed || !mounted) return;
    await cubit.approveStagingAsNew(item, lockManualPrice: false);
  }

  Future<void> _handleBatchApprove(List<OnDemandStagingItemModel> items) async {
    if (items.isEmpty) return;
    FocusManager.instance.primaryFocus?.unfocus();
    final bool isArabic = context.isArabicRead;
    final OnDemandCubit cubit = context.read<OnDemandCubit>();

    final int withoutCleanCount = items
        .where((item) => !item.hasDuplicateMatch && !_hasCleanImage(item))
        .length;
    final int stockOverlapInBatchCount =
        items.where((item) => _findStockOverlap(item) != null).length;

    final bool? confirmed = await OnDemandUI.showDarkModal<bool>(
      context: context,
      isLight: true,
      title: isArabic
          ? 'اعتماد ${_formatCount(items.length, isArabic)} عنصر'
          : 'Approve ${items.length} Items',
      maxHeightFactor: 0.52,
      builder: (modalContext) {
        return Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              isArabic
                  ? 'سيتم نشر الجديد ودمج/تحديث المطابق وتخطّي غير المكتمل.'
                  : 'New items will be published, matches merged/updated, and incomplete skipped.',
              style: const TextStyle(
                fontFamily: OnDemandUI.fontFamily,
                color: OnDemandUI.brandNavy,
                fontSize: 12.5,
                fontWeight: FontWeight.w600,
              ),
            ),
            if (stockOverlapInBatchCount > 0) ...[
              const SizedBox(height: 10),
              Container(
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: Colors.amber.shade50,
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(color: OnDemandUI.brandOrange, width: 1.3),
                ),
                child: Text(
                  isArabic
                      ? 'تنبيه تقاطع: ${_formatCount(stockOverlapInBatchCount, isArabic)} عنصر موجود بالفعل في المخزون الفعلي — راجعهم قبل النشر لتجنب ازدواجية العرض.'
                      : 'Overlap Alert: $stockOverlapInBatchCount items already exist in owned stock.',
                  style: const TextStyle(
                    fontFamily: OnDemandUI.fontFamily,
                    color: OnDemandUI.brandNavy,
                    fontSize: 12,
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ),
            ],
            if (withoutCleanCount > 0) ...[
              const SizedBox(height: 10),
              Container(
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: OnDemandUI.lightCard,
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(color: OnDemandUI.brandOrange),
                ),
                child: Text(
                  isArabic
                      ? '${_formatCount(withoutCleanCount, isArabic)} منتج بدون صورة نظيفة (سيُنشر بصورة المورد).'
                      : '$withoutCleanCount items without clean image (raw photo will be used).',
                  style: const TextStyle(
                    fontFamily: OnDemandUI.fontFamily,
                    color: OnDemandUI.brandNavy,
                    fontSize: 12,
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ),
            ],
            const SizedBox(height: 16),
            Row(
              children: [
                Expanded(
                  child: OutlinedButton(
                    onPressed: () => Navigator.of(modalContext).pop(false),
                    style: OutlinedButton.styleFrom(
                      backgroundColor: OnDemandUI.lightCard,
                      foregroundColor: OnDemandUI.brandNavy,
                      side: const BorderSide(color: OnDemandUI.lightBorder),
                      padding: const EdgeInsets.symmetric(vertical: 11),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(11),
                      ),
                    ),
                    child: Text(
                      isArabic ? 'إلغاء' : 'Cancel',
                      style: const TextStyle(
                        fontFamily: OnDemandUI.fontFamily,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: ElevatedButton.icon(
                    onPressed: () => Navigator.of(modalContext).pop(true),
                    style: ElevatedButton.styleFrom(
                      backgroundColor: OnDemandUI.brandOrange,
                      foregroundColor: OnDemandUI.brandNavy,
                      elevation: 0,
                      padding: const EdgeInsets.symmetric(vertical: 11),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(11),
                      ),
                    ),
                    icon: const Icon(Icons.done_all_rounded, size: 18),
                    label: Text(
                      isArabic ? 'اعتماد' : 'Approve',
                      style: const TextStyle(
                        fontFamily: OnDemandUI.fontFamily,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ],
        );
      },
    );

    if (confirmed == true && mounted) {
      await cubit.batchApproveStagingItems(items);
      if (mounted) {
        setState(() {
          _selectionMode = false;
          _selectedIds.clear();
        });
      }
    }
  }

  Future<void> _handleBatchReject(List<String> ids) async {
    if (ids.isEmpty) return;
    FocusManager.instance.primaryFocus?.unfocus();
    final bool isArabic = context.isArabicRead;
    final OnDemandCubit cubit = context.read<OnDemandCubit>();

    final bool? confirmed = await OnDemandUI.showDarkModal<bool>(
      context: context,
      isLight: true,
      title: isArabic
          ? 'حذف ${_formatCount(ids.length, isArabic)} عنصر'
          : 'Delete ${ids.length} Items',
      maxHeightFactor: 0.36,
      builder: (modalContext) {
        return Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              isArabic
                  ? 'سيتم حذف العناصر المحددة وصورها المؤقتة.'
                  : 'Selected items and temp images will be deleted.',
              style: const TextStyle(
                fontFamily: OnDemandUI.fontFamily,
                color: OnDemandUI.brandNavy,
                fontSize: 12.5,
                fontWeight: FontWeight.w600,
              ),
            ),
            const SizedBox(height: 16),
            Row(
              children: [
                Expanded(
                  child: OutlinedButton(
                    onPressed: () => Navigator.of(modalContext).pop(false),
                    style: OutlinedButton.styleFrom(
                      backgroundColor: OnDemandUI.lightCard,
                      foregroundColor: OnDemandUI.brandNavy,
                      side: const BorderSide(color: OnDemandUI.lightBorder),
                      padding: const EdgeInsets.symmetric(vertical: 11),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(11),
                      ),
                    ),
                    child: Text(
                      isArabic ? 'إلغاء' : 'Cancel',
                      style: const TextStyle(
                        fontFamily: OnDemandUI.fontFamily,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: ElevatedButton.icon(
                    onPressed: () => Navigator.of(modalContext).pop(true),
                    style: ElevatedButton.styleFrom(
                      backgroundColor: OnDemandUI.brandNavy,
                      foregroundColor: OnDemandUI.brandOrange,
                      elevation: 0,
                      padding: const EdgeInsets.symmetric(vertical: 11),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(11),
                      ),
                    ),
                    icon: const Icon(Icons.delete_sweep_rounded, size: 18),
                    label: Text(
                      isArabic ? 'حذف' : 'Delete',
                      style: const TextStyle(
                        fontFamily: OnDemandUI.fontFamily,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ],
        );
      },
    );

    if (confirmed == true && mounted) {
      await cubit.batchRejectStagingItems(ids);
      if (mounted) {
        setState(() {
          _selectionMode = false;
          _selectedIds.clear();
        });
      }
    }
  }

  Future<void> _openItemEditorModal(OnDemandStagingItemModel item) async {
    FocusManager.instance.primaryFocus?.unfocus();
    final bool isArabic = context.isArabicRead;
    final OnDemandCubit cubit = context.read<OnDemandCubit>();
    final config = cubit.state.config;

    final TextEditingController nameController = TextEditingController(
      text: _isAiFailed(item) ? '' : item.selectedName,
    );
    final TextEditingController brandController =
    TextEditingController(text: item.brand);
    final TextEditingController modelController =
    TextEditingController(text: item.modelNumber);
    final TextEditingController wholesaleController = TextEditingController(
      text: item.extractedWholesalePrice > 0
          ? _cleanNum(item.extractedWholesalePrice)
          : '',
    );
    final TextEditingController sellingController = TextEditingController(
      text: item.calculatedSellingPrice > 0
          ? _cleanNum(item.calculatedSellingPrice)
          : '',
    );
    final TextEditingController descriptionController =
    TextEditingController(text: item.aiGeneratedDescription);

    final List<TextEditingController> allControllers = [
      nameController,
      brandController,
      modelController,
      wholesaleController,
      sellingController,
      descriptionController,
    ];

    String mainCategory =
    OnDemandTaxonomy.categories.containsKey(item.suggestedCategory)
        ? item.suggestedCategory
        : 'Uncategorized';
    List<String> subCategories =
    OnDemandTaxonomy.subCategoriesFor(mainCategory);
    String subCategory = subCategories.contains(item.suggestedSubCategory)
        ? item.suggestedSubCategory
        : subCategories.first;

    final List<String> cleanImages = _extractRealCleanImages(item);
    final List<String> allSourcePhotos = item.allSourceImages;
    int selectedSourceIndex = 0;

    final OnDemandSupplierModel? supplierObject = cubit.state.suppliers
        .where((supplier) => supplier.id == item.supplierId)
        .cast<OnDemandSupplierModel?>()
        .firstWhere((_) => true, orElse: () => null);

    double computeAutoSelling(double wholesale) {
      if (wholesale <= 0) return 0.0;
      return config.calculateSellingPrice(
        wholesale,
        supplierCustomPercent: supplierObject?.customProfitPercent,
        supplierCustomFloorEgp: supplierObject?.customMinProfitFloorEgp,
      );
    }

    final double initialAutoSell =
    computeAutoSelling(item.extractedWholesalePrice);
    bool lockManualPrice = item.extractedWholesalePrice > 0 &&
        item.calculatedSellingPrice > 0 &&
        (item.calculatedSellingPrice - initialAutoSell).abs() > 0.5;

    bool isCropping = false;
    bool isGeneratingDesc = false;
    bool isSubmitting = false;
    String? localCropError;

    void recalculateSellingFromWholesale(
        String value,
        void Function(void Function()) setModalState,
        ) {
      final double wholesaleValue = odParseDouble(value);
      if (wholesaleValue > 0 && !lockManualPrice) {
        final double calculated = computeAutoSelling(wholesaleValue);
        setModalState(() {
          sellingController.text = _cleanNum(calculated);
        });
      }
    }

    try {
      await OnDemandUI.showDarkModal<void>(
        context: context,
        isLight: true,
        title: isArabic ? 'مراجعة المنتج' : 'Review Product',
        maxHeightFactor: 0.94,
        builder: (_) {
          return StatefulBuilder(
            builder: (ctx, setModalState) {
              final String activeSourceUrl = allSourcePhotos.isNotEmpty
                  ? allSourcePhotos[selectedSourceIndex.clamp(
                0,
                allSourcePhotos.length - 1,
              )]
                  : '';

              final ProductMatchResult? liveStockOverlap =
              _findStockOverlapForValues(
                name: nameController.text,
                brand: brandController.text,
                modelNumber: modelController.text,
              );

              return Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (liveStockOverlap != null) ...[
                    _buildStockOverlapBanner(
                      overlap: liveStockOverlap,
                      supplierWholesale:
                      odParseDouble(wholesaleController.text),
                      isArabic: isArabic,
                    ),
                    const SizedBox(height: 10),
                  ],
                  if (allSourcePhotos.isNotEmpty) ...[
                    Container(
                      padding: const EdgeInsets.all(10),
                      decoration: BoxDecoration(
                        color: OnDemandUI.lightCard,
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(color: OnDemandUI.lightBorder),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Row(
                            children: [
                              GestureDetector(
                                onTap: () => _openImageZoomDialog(
                                  activeSourceUrl,
                                  caption: isArabic
                                      ? 'صورة المورد (${item.supplierName})'
                                      : 'Supplier Photo (${item.supplierName})',
                                ),
                                child: Stack(
                                  children: [
                                    ClipRRect(
                                      borderRadius: BorderRadius.circular(10),
                                      child: Image.network(
                                        activeSourceUrl,
                                        width: 68,
                                        height: 68,
                                        fit: BoxFit.cover,
                                        errorBuilder: (_, _, _) =>
                                            _imgFallback(),
                                      ),
                                    ),
                                    Positioned(
                                      bottom: 3,
                                      left: 3,
                                      child: Container(
                                        padding: const EdgeInsets.all(3),
                                        decoration: const BoxDecoration(
                                          color: OnDemandUI.brandNavy,
                                          shape: BoxShape.circle,
                                        ),
                                        child: const Icon(
                                          Icons.zoom_in_rounded,
                                          color: OnDemandUI.brandOrange,
                                          size: 13,
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                              const SizedBox(width: 10),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      allSourcePhotos.length > 1
                                          ? (isArabic
                                          ? 'صور المورد (${_formatCount(allSourcePhotos.length, isArabic)} زوايا)'
                                          : 'Supplier Photos (${allSourcePhotos.length} angles)')
                                          : (isArabic
                                          ? 'صورة المورد (اضغط للتكبير)'
                                          : 'Supplier Photo'),
                                      style: const TextStyle(
                                        fontFamily: OnDemandUI.fontFamily,
                                        color: OnDemandUI.brandNavy,
                                        fontSize: 12,
                                        fontWeight: FontWeight.bold,
                                      ),
                                    ),
                                    const SizedBox(height: 6),
                                    SizedBox(
                                      height: 32,
                                      child: OutlinedButton.icon(
                                        onPressed: (isCropping || isSubmitting)
                                            ? null
                                            : () async {
                                          FocusManager
                                              .instance.primaryFocus
                                              ?.unfocus();
                                          if (!await _ensureOnline(ctx)) {
                                            return;
                                          }
                                          setModalState(() {
                                            isCropping = true;
                                            localCropError = null;
                                          });
                                          try {
                                            final String? croppedUrl =
                                            await _cropSupplierImageAndUpload(
                                              activeSourceUrl,
                                            );
                                            if (!ctx.mounted) return;
                                            FocusManager
                                                .instance.primaryFocus
                                                ?.unfocus();
                                            if (croppedUrl != null &&
                                                croppedUrl.isNotEmpty) {
                                              setModalState(() {
                                                cleanImages.insert(
                                                  0,
                                                  croppedUrl,
                                                );
                                                isCropping = false;
                                              });
                                            } else {
                                              setModalState(
                                                    () => isCropping = false,
                                              );
                                            }
                                          } catch (e) {
                                            if (!ctx.mounted) return;
                                            FocusManager
                                                .instance.primaryFocus
                                                ?.unfocus();
                                            setModalState(() {
                                              isCropping = false;
                                              localCropError = e
                                                  .toString()
                                                  .replaceFirst(
                                                RegExp(
                                                  r'^Exception:\s*',
                                                ),
                                                '',
                                              )
                                                  .trim();
                                            });
                                          }
                                        },
                                        style: OutlinedButton.styleFrom(
                                          backgroundColor: OnDemandUI.lightBg,
                                          foregroundColor: OnDemandUI.brandNavy,
                                          side: const BorderSide(
                                            color: OnDemandUI.brandOrange,
                                          ),
                                          padding: const EdgeInsets.symmetric(
                                            horizontal: 10,
                                          ),
                                          shape: RoundedRectangleBorder(
                                            borderRadius:
                                            BorderRadius.circular(8),
                                          ),
                                        ),
                                        icon: isCropping
                                            ? const SizedBox(
                                          width: 13,
                                          height: 13,
                                          child:
                                          CircularProgressIndicator(
                                            strokeWidth: 2,
                                            color: OnDemandUI.brandOrange,
                                          ),
                                        )
                                            : const Icon(
                                          Icons.crop_rounded,
                                          size: 15,
                                          color: OnDemandUI.brandOrange,
                                        ),
                                        label: Text(
                                          isArabic
                                              ? 'قص لوجو المورد'
                                              : 'Crop Logo',
                                          style: const TextStyle(
                                            fontFamily: OnDemandUI.fontFamily,
                                            fontSize: 11.5,
                                            fontWeight: FontWeight.bold,
                                          ),
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ],
                          ),
                          if (allSourcePhotos.length > 1) ...[
                            const SizedBox(height: 8),
                            SizedBox(
                              height: 52,
                              child: ListView.separated(
                                scrollDirection: Axis.horizontal,
                                itemCount: allSourcePhotos.length,
                                separatorBuilder: (_, _) =>
                                const SizedBox(width: 6),
                                itemBuilder: (_, index) {
                                  final bool active =
                                      index == selectedSourceIndex;
                                  return GestureDetector(
                                    onTap: () => setModalState(
                                          () => selectedSourceIndex = index,
                                    ),
                                    child: Container(
                                      decoration: BoxDecoration(
                                        borderRadius: BorderRadius.circular(8),
                                        border: Border.all(
                                          color: active
                                              ? OnDemandUI.brandOrange
                                              : OnDemandUI.lightBorder,
                                          width: active ? 2 : 1,
                                        ),
                                      ),
                                      child: ClipRRect(
                                        borderRadius: BorderRadius.circular(7),
                                        child: Image.network(
                                          allSourcePhotos[index],
                                          width: 50,
                                          height: 50,
                                          fit: BoxFit.cover,
                                          errorBuilder: (_, _, _) =>
                                              _imgFallback(size: 50),
                                        ),
                                      ),
                                    ),
                                  );
                                },
                              ),
                            ),
                          ],
                        ],
                      ),
                    ),
                    if (localCropError != null &&
                        localCropError!.isNotEmpty) ...[
                      const SizedBox(height: 6),
                      Text(
                        localCropError!,
                        style: const TextStyle(
                          fontFamily: OnDemandUI.fontFamily,
                          color: OnDemandUI.brandNavy,
                          fontSize: 11.5,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                    ],
                    const SizedBox(height: 10),
                  ],
                  Row(
                    children: [
                      const Icon(
                        Icons.photo_library_rounded,
                        size: 16,
                        color: OnDemandUI.brandOrange,
                      ),
                      const SizedBox(width: 6),
                      Expanded(
                        child: Text(
                          cleanImages.isNotEmpty
                              ? (isArabic
                              ? 'الصور النظيفة (${_formatCount(cleanImages.length, isArabic)})'
                              : 'Clean Images (${cleanImages.length})')
                              : (isArabic
                              ? 'لا توجد صورة نظيفة بعد'
                              : 'No clean image yet'),
                          style: const TextStyle(
                            fontFamily: OnDemandUI.fontFamily,
                            color: OnDemandUI.brandNavy,
                            fontSize: 12,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  if (cleanImages.isNotEmpty) ...[
                    SizedBox(
                      height: 88,
                      child: ListView.separated(
                        scrollDirection: Axis.horizontal,
                        itemCount: cleanImages.length,
                        separatorBuilder: (_, _) => const SizedBox(width: 8),
                        itemBuilder: (_, index) {
                          final String url = cleanImages[index];
                          return Stack(
                            children: [
                              GestureDetector(
                                onTap: () => _openImageZoomDialog(
                                  url,
                                  caption: isArabic
                                      ? 'صورة نظيفة ${_formatCount(index + 1, isArabic)}'
                                      : 'Clean Image ${index + 1}',
                                ),
                                child: Container(
                                  decoration: BoxDecoration(
                                    borderRadius: BorderRadius.circular(12),
                                    border: Border.all(
                                      color: OnDemandUI.lightBorder,
                                    ),
                                  ),
                                  child: ClipRRect(
                                    borderRadius: BorderRadius.circular(11),
                                    child: Container(
                                      width: 86,
                                      height: 86,
                                      color: Colors.white,
                                      child: Image.network(
                                        url,
                                        fit: BoxFit.contain,
                                        errorBuilder: (_, _, _) => Container(
                                          width: 86,
                                          height: 86,
                                          color: OnDemandUI.lightBg,
                                          child: const Icon(
                                            Icons.broken_image_rounded,
                                            color: OnDemandUI.lightMutedText,
                                          ),
                                        ),
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                              Positioned(
                                top: 4,
                                right: 4,
                                child: GestureDetector(
                                  onTap: isSubmitting
                                      ? null
                                      : () => setModalState(
                                        () => cleanImages.removeAt(index),
                                  ),
                                  child: Container(
                                    padding: const EdgeInsets.all(3),
                                    decoration: const BoxDecoration(
                                      color: OnDemandUI.brandNavy,
                                      shape: BoxShape.circle,
                                    ),
                                    child: const Icon(
                                      Icons.close,
                                      size: 13,
                                      color: OnDemandUI.brandOrange,
                                    ),
                                  ),
                                ),
                              ),
                            ],
                          );
                        },
                      ),
                    ),
                    const SizedBox(height: 10),
                  ],
                  ElevatedButton.icon(
                    onPressed: isSubmitting
                        ? null
                        : () async {
                      FocusManager.instance.primaryFocus?.unfocus();
                      if (!await _ensureOnline(ctx)) return;
                      if (!ctx.mounted) return;

                      final String initialQuery = _buildGoogleSearchQuery(
                        name: nameController.text,
                        brand: brandController.text,
                        model: modelController.text,
                        subCategory: subCategory,
                      );

                      final List<String>? pickedUrls =
                      await showDialog<List<String>>(
                        context: ctx,
                        builder: (_) => GoogleImagePickerDialog(
                          productName: initialQuery,
                          isDarkTheme: false,
                          storageFolder: 'products_images',
                        ),
                      );

                      FocusManager.instance.primaryFocus?.unfocus();
                      if (pickedUrls != null &&
                          pickedUrls.isNotEmpty &&
                          ctx.mounted) {
                        setModalState(() {
                          for (final url in pickedUrls.reversed) {
                            if (!cleanImages.contains(url)) {
                              cleanImages.insert(0, url);
                            }
                          }
                        });
                      }
                    },
                    style: ElevatedButton.styleFrom(
                      backgroundColor: OnDemandUI.brandNavy,
                      foregroundColor: OnDemandUI.brandOrange,
                      elevation: 0,
                      padding: const EdgeInsets.symmetric(vertical: 12),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(12),
                      ),
                    ),
                    icon: const Icon(Icons.image_search_rounded, size: 19),
                    label: Text(
                      isArabic
                          ? 'جلب صور نظيفة من جوجل'
                          : 'Pick Clean Images from Google',
                      style: const TextStyle(
                        fontFamily: OnDemandUI.fontFamily,
                        fontSize: 12.5,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                  ),
                  const SizedBox(height: 12),
                  if (item.aiNameSuggestions.isNotEmpty) ...[
                    Text(
                      isArabic ? 'اقتراحات الـ AI:' : 'AI Suggestions:',
                      style: const TextStyle(
                        fontFamily: OnDemandUI.fontFamily,
                        color: OnDemandUI.brandNavy,
                        fontSize: 11.5,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                    const SizedBox(height: 6),
                    Wrap(
                      spacing: 6,
                      runSpacing: 6,
                      children: item.aiNameSuggestions.map((suggestion) {
                        final bool active =
                            nameController.text.trim() == suggestion.trim();
                        return InkWell(
                          onTap: () => setModalState(
                                () => nameController.text = suggestion,
                          ),
                          borderRadius: BorderRadius.circular(10),
                          child: Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 10,
                              vertical: 6,
                            ),
                            decoration: BoxDecoration(
                              color: active
                                  ? OnDemandUI.brandNavy
                                  : OnDemandUI.lightCard,
                              borderRadius: BorderRadius.circular(10),
                              border: Border.all(
                                color: active
                                    ? OnDemandUI.brandOrange
                                    : OnDemandUI.lightBorder,
                              ),
                            ),
                            child: Text(
                              suggestion,
                              style: TextStyle(
                                fontFamily: OnDemandUI.fontFamily,
                                color: active
                                    ? OnDemandUI.brandOrange
                                    : OnDemandUI.brandNavy,
                                fontSize: 12,
                                fontWeight: FontWeight.bold,
                              ),
                            ),
                          ),
                        );
                      }).toList(),
                    ),
                    const SizedBox(height: 10),
                  ],
                  TextField(
                    controller: nameController,
                    onChanged: (_) => setModalState(() {}),
                    style: const TextStyle(
                      fontFamily: OnDemandUI.fontFamily,
                      color: OnDemandUI.brandNavy,
                      fontWeight: FontWeight.bold,
                    ),
                    decoration: OnDemandUI.fieldDecoration(
                      isArabic ? 'اسم المنتج *' : 'Product Name *',
                      prefixIcon: Icons.edit_rounded,
                      isLight: true,
                    ),
                  ),
                  const SizedBox(height: 10),
                  Row(
                    children: [
                      Expanded(
                        child: TextField(
                          controller: brandController,
                          onChanged: (_) => setModalState(() {}),
                          style: const TextStyle(
                            fontFamily: OnDemandUI.fontFamily,
                            color: OnDemandUI.brandNavy,
                          ),
                          decoration: OnDemandUI.fieldDecoration(
                            isArabic ? 'الماركة' : 'Brand',
                            isLight: true,
                          ),
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: TextField(
                          controller: modelController,
                          onChanged: (_) => setModalState(() {}),
                          style: const TextStyle(
                            fontFamily: OnDemandUI.fontFamily,
                            color: OnDemandUI.brandNavy,
                          ),
                          decoration: OnDemandUI.fieldDecoration(
                            isArabic ? 'الموديل' : 'Model',
                            isLight: true,
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  Row(
                    children: [
                      Expanded(
                        child: TextField(
                          controller: wholesaleController,
                          keyboardType: const TextInputType.numberWithOptions(
                            decimal: true,
                          ),
                          inputFormatters: [_decimalFormatter],
                          onChanged: (value) => recalculateSellingFromWholesale(
                            value,
                            setModalState,
                          ),
                          style: const TextStyle(
                            fontFamily: OnDemandUI.fontFamily,
                            color: OnDemandUI.brandNavy,
                            fontWeight: FontWeight.bold,
                          ),
                          decoration: OnDemandUI.fieldDecoration(
                            isArabic ? 'سعر الجملة *' : 'Wholesale *',
                            prefixIcon: Icons.price_change_rounded,
                            isLight: true,
                          ),
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: TextField(
                          controller: sellingController,
                          keyboardType: const TextInputType.numberWithOptions(
                            decimal: true,
                          ),
                          inputFormatters: [_decimalFormatter],
                          onChanged: (value) {
                            final double entered = odParseDouble(value);
                            final double autoSell = computeAutoSelling(
                              odParseDouble(wholesaleController.text),
                            );
                            final bool shouldLock = entered > 0 &&
                                autoSell > 0 &&
                                (entered - autoSell).abs() > 0.5;
                            if (shouldLock != lockManualPrice) {
                              setModalState(
                                    () => lockManualPrice = shouldLock,
                              );
                            }
                          },
                          style: const TextStyle(
                            fontFamily: OnDemandUI.fontFamily,
                            color: OnDemandUI.brandNavy,
                            fontWeight: FontWeight.bold,
                          ),
                          decoration: OnDemandUI.fieldDecoration(
                            isArabic ? 'سعر البيع' : 'Selling Price',
                            prefixIcon: Icons.sell_rounded,
                            isLight: true,
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 6,
                    ),
                    decoration: BoxDecoration(
                      color: OnDemandUI.lightCard,
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(
                        color: lockManualPrice
                            ? OnDemandUI.brandOrange
                            : OnDemandUI.lightBorder,
                      ),
                    ),
                    child: Row(
                      children: [
                        Icon(
                          lockManualPrice
                              ? Icons.lock_outline_rounded
                              : Icons.auto_graph_rounded,
                          size: 18,
                          color: OnDemandUI.brandOrange,
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            lockManualPrice
                                ? (isArabic
                                ? 'سعر بيع يدوي ثابت'
                                : 'Fixed Selling Price')
                                : (isArabic
                                ? 'تسعير ديناميكي تلقائي'
                                : 'Dynamic Auto Pricing'),
                            style: const TextStyle(
                              fontFamily: OnDemandUI.fontFamily,
                              color: OnDemandUI.brandNavy,
                              fontSize: 12,
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                        ),
                        Switch.adaptive(
                          value: lockManualPrice,
                          activeTrackColor: OnDemandUI.brandOrange,
                          onChanged: (value) {
                            setModalState(() {
                              lockManualPrice = value;
                              if (!value) {
                                final double wholesaleValue =
                                odParseDouble(wholesaleController.text);
                                if (wholesaleValue > 0) {
                                  sellingController.text = _cleanNum(
                                    computeAutoSelling(wholesaleValue),
                                  );
                                }
                              }
                            });
                          },
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 10),
                  OnDemandUI.buildModalSelectorField(
                    label: isArabic ? 'القسم الرئيسي' : 'Main Category',
                    valueText: mainCategory,
                    icon: Icons.category_rounded,
                    isLight: true,
                    onTap: () async {
                      final String? picked =
                      await OnDemandUI.showOptionPickerModal<String>(
                        context: ctx,
                        isLight: true,
                        title: isArabic ? 'القسم الرئيسي' : 'Main Category',
                        selectedValue: mainCategory,
                        options: OnDemandTaxonomy.mainCategories
                            .map(
                              (category) => OnDemandPickerOption(
                            value: category,
                            label: category,
                            icon: Icons.folder_outlined,
                          ),
                        )
                            .toList(),
                      );
                      if (picked != null && ctx.mounted) {
                        setModalState(() {
                          mainCategory = picked;
                          subCategories =
                              OnDemandTaxonomy.subCategoriesFor(picked);
                          subCategory = subCategories.first;
                        });
                      }
                    },
                  ),
                  const SizedBox(height: 10),
                  OnDemandUI.buildModalSelectorField(
                    label: isArabic ? 'القسم الفرعي' : 'Sub-Category',
                    valueText: subCategory,
                    icon: Icons.account_tree_outlined,
                    isLight: true,
                    onTap: () async {
                      final String? picked =
                      await OnDemandUI.showOptionPickerModal<String>(
                        context: ctx,
                        isLight: true,
                        title: isArabic ? 'القسم الفرعي' : 'Sub-Category',
                        selectedValue: subCategory,
                        options: subCategories
                            .map(
                              (sub) => OnDemandPickerOption(
                            value: sub,
                            label: sub,
                            icon: Icons.subdirectory_arrow_right_rounded,
                          ),
                        )
                            .toList(),
                      );
                      if (picked != null && ctx.mounted) {
                        setModalState(() => subCategory = picked);
                      }
                    },
                  ),
                  const SizedBox(height: 10),
                  Row(
                    children: [
                      Text(
                        isArabic ? 'وصف المنتج' : 'Description',
                        style: const TextStyle(
                          fontFamily: OnDemandUI.fontFamily,
                          color: OnDemandUI.brandNavy,
                          fontSize: 12.5,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                      const Spacer(),
                      InkWell(
                        onTap: (isGeneratingDesc || isSubmitting)
                            ? null
                            : () async {
                          if (nameController.text.trim().isEmpty) return;
                          if (!await _ensureOnline(ctx)) return;
                          if (!ctx.mounted) return;
                          setModalState(() => isGeneratingDesc = true);
                          final String? generated =
                          await cubit.generateAiDescription(
                            nameController.text.trim(),
                          );
                          if (!ctx.mounted) return;
                          setModalState(() {
                            isGeneratingDesc = false;
                            if (generated != null &&
                                generated.isNotEmpty) {
                              descriptionController.text = generated;
                            }
                          });
                        },
                        borderRadius: BorderRadius.circular(8),
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 10,
                            vertical: 5,
                          ),
                          decoration: BoxDecoration(
                            color: OnDemandUI.brandNavy,
                            borderRadius: BorderRadius.circular(8),
                            border: Border.all(color: OnDemandUI.brandOrange),
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              if (isGeneratingDesc)
                                const SizedBox(
                                  width: 13,
                                  height: 13,
                                  child: CircularProgressIndicator(
                                    strokeWidth: 2,
                                    color: OnDemandUI.brandOrange,
                                  ),
                                )
                              else
                                const Icon(
                                  Icons.auto_awesome_rounded,
                                  color: OnDemandUI.brandOrange,
                                  size: 15,
                                ),
                              const SizedBox(width: 4),
                              Text(
                                isArabic ? 'توليد AI' : 'AI Gen',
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
                      ),
                    ],
                  ),
                  const SizedBox(height: 6),
                  TextField(
                    controller: descriptionController,
                    maxLines: 3,
                    style: const TextStyle(
                      fontFamily: OnDemandUI.fontFamily,
                      color: OnDemandUI.brandNavy,
                      fontSize: 12.5,
                    ),
                    decoration: OnDemandUI.fieldDecoration(
                      isArabic
                          ? 'اكتب الوصف أو يُولّد تلقائياً عند النشر'
                          : 'Write description or auto-generate on publish',
                      isLight: true,
                    ),
                  ),
                  const SizedBox(height: 16),
                  Row(
                    children: [
                      Expanded(
                        child: OutlinedButton(
                          onPressed: isSubmitting
                              ? null
                              : () {
                            FocusManager.instance.primaryFocus?.unfocus();
                            if (ctx.mounted && Navigator.canPop(ctx)) {
                              Navigator.of(ctx).pop();
                            }
                          },
                          style: OutlinedButton.styleFrom(
                            backgroundColor: OnDemandUI.lightCard,
                            foregroundColor: OnDemandUI.brandNavy,
                            side:
                            const BorderSide(color: OnDemandUI.lightBorder),
                            padding: const EdgeInsets.symmetric(vertical: 12),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(12),
                            ),
                          ),
                          child: Text(
                            isArabic ? 'إلغاء' : 'Cancel',
                            style: const TextStyle(
                              fontFamily: OnDemandUI.fontFamily,
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: ElevatedButton(
                          onPressed: isSubmitting
                              ? null
                              : () async {
                            FocusManager.instance.primaryFocus?.unfocus();
                            setModalState(() => isSubmitting = true);
                            final OnDemandStagingItemModel updatedDraft =
                            item.copyWith(
                              selectedName: nameController.text.trim(),
                              brand: brandController.text.trim(),
                              modelNumber: modelController.text.trim(),
                              suggestedCategory: mainCategory,
                              suggestedSubCategory: subCategory,
                              extractedWholesalePrice:
                              odParseDouble(wholesaleController.text),
                              calculatedSellingPrice:
                              odParseDouble(sellingController.text),
                              aiGeneratedDescription:
                              descriptionController.text.trim(),
                              cleanImages: cleanImages,
                            );
                            await cubit.updateStagingDraft(updatedDraft);
                            if (ctx.mounted && Navigator.canPop(ctx)) {
                              Navigator.of(ctx).pop();
                            }
                          },
                          style: ElevatedButton.styleFrom(
                            backgroundColor: OnDemandUI.brandNavy,
                            foregroundColor: OnDemandUI.brandOrange,
                            elevation: 0,
                            padding: const EdgeInsets.symmetric(vertical: 12),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(12),
                            ),
                          ),
                          child: Text(
                            isArabic ? 'حفظ' : 'Save',
                            style: const TextStyle(
                              fontFamily: OnDemandUI.fontFamily,
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        flex: 2,
                        child: ElevatedButton.icon(
                          onPressed: isSubmitting
                              ? null
                              : () async {
                            FocusManager.instance.primaryFocus?.unfocus();
                            final double enteredWholesale =
                            odParseDouble(wholesaleController.text);
                            final double enteredSelling =
                            odParseDouble(sellingController.text);

                            final bool proceed =
                            await _confirmPrePublishChecks(
                              hostContext: ctx,
                              hasCleanImage: cleanImages.isNotEmpty,
                              wholesalePrice: enteredWholesale,
                              sellingPrice: enteredSelling,
                              stockOverlap: liveStockOverlap,
                            );
                            if (!proceed || !ctx.mounted) return;

                            setModalState(() => isSubmitting = true);
                            final OnDemandStagingItemModel readyItem =
                            item.copyWith(
                              selectedName: nameController.text.trim(),
                              brand: brandController.text.trim(),
                              modelNumber: modelController.text.trim(),
                              suggestedCategory: mainCategory,
                              suggestedSubCategory: subCategory,
                              extractedWholesalePrice: enteredWholesale,
                              calculatedSellingPrice: enteredSelling,
                              aiGeneratedDescription:
                              descriptionController.text.trim(),
                              cleanImages: cleanImages,
                            );
                            final bool ok =
                            await cubit.approveStagingAsNew(
                              readyItem,
                              lockManualPrice: lockManualPrice,
                            );
                            if (!ctx.mounted) return;
                            if (ok) {
                              if (Navigator.canPop(ctx)) {
                                Navigator.of(ctx).pop();
                              }
                            } else {
                              setModalState(() => isSubmitting = false);
                            }
                          },
                          style: ElevatedButton.styleFrom(
                            backgroundColor: OnDemandUI.brandOrange,
                            foregroundColor: OnDemandUI.brandNavy,
                            elevation: 0,
                            padding: const EdgeInsets.symmetric(vertical: 12),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(12),
                            ),
                          ),
                          icon: isSubmitting
                              ? const SizedBox(
                            width: 16,
                            height: 16,
                            child: CircularProgressIndicator(
                              strokeWidth: 2,
                              color: OnDemandUI.brandNavy,
                            ),
                          )
                              : const Icon(Icons.publish_rounded, size: 18),
                          label: Text(
                            isArabic ? 'اعتماد ونشر' : 'Publish',
                            style: const TextStyle(
                              fontFamily: OnDemandUI.fontFamily,
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                ],
              );
            },
          );
        },
      );
    } finally {
      FocusManager.instance.primaryFocus?.unfocus();
      _disposeControllersSafely(allControllers);
    }
  }

  @override
  Widget build(BuildContext context) {
    final bool isArabic = context.isArabic;

    return Directionality(
      textDirection: context.appDirection,
      child: BlocListener<OnDemandCubit, OnDemandState>(
        listenWhen: (previous, current) =>
        current.feedbackNonce != _lastHandledNonce &&
            current.feedbackNonce != previous.feedbackNonce,
        listener: (context, state) async {
          _lastHandledNonce = state.feedbackNonce;
          if (!mounted || ModalRoute.of(context)?.isCurrent != true) return;

          final OnDemandCubit cubit = context.read<OnDemandCubit>();
          final bool useArabic = context.isArabicRead;

          if (state.errorMessage != null && state.errorMessage!.isNotEmpty) {
            final String message = state.errorMessage!;
            cubit.clearFeedback();
            await OnDemandUI.showStatusDialog(
              context: context,
              title: useArabic ? 'تنبيه' : 'Notice',
              message: message,
              isError: true,
            );
          } else if (state.successMessage != null &&
              state.successMessage!.isNotEmpty) {
            final String message = state.successMessage!;
            cubit.clearFeedback();
            await OnDemandUI.showStatusDialog(
              context: context,
              title: useArabic ? 'تم' : 'Done',
              message: message,
            );
          }
        },
        child: BlocBuilder<OnDemandCubit, OnDemandState>(
          builder: (context, state) {
            final List<OnDemandStagingItemModel> allPending =
                state.pendingStagingItems;
            final int aiFailedCount = allPending.where(_isAiFailed).length;
            final int stockOverlapCount = allPending
                .where((item) => _findStockOverlap(item) != null)
                .length;
            final lastBatch = state.lastBatchSummary;

            final List<OnDemandStagingItemModel> pending =
            allPending.where((item) {
              if (_selectedFilter == 'quarantine' &&
                  item.type != StagingItemType.quarantinePriceAnomaly) {
                return false;
              }
              if (_selectedFilter == 'duplicates' &&
                  !item.hasDuplicateMatch &&
                  !item.isInboxDuplicate) {
                return false;
              }
              if (_selectedFilter == 'low_trust' &&
                  item.aiConfidenceScore >=
                      state.config.aiConfidenceThreshold) {
                return false;
              }
              if (_selectedFilter == 'ai_failed' && !_isAiFailed(item)) {
                return false;
              }
              if (_selectedFilter == 'stock_overlap' &&
                  _findStockOverlap(item) == null) {
                return false;
              }
              if (_searchQuery.trim().isNotEmpty) {
                final String query = _searchQuery.trim().toLowerCase();
                return item.selectedName.toLowerCase().contains(query) ||
                    item.supplierName.toLowerCase().contains(query) ||
                    item.modelNumber.toLowerCase().contains(query) ||
                    item.brand.toLowerCase().contains(query);
              }
              return true;
            }).toList();

            final List<OnDemandStagingItemModel> visibleSelectedItems = pending
                .where((item) => _selectedIds.contains(item.id))
                .toList();
            final bool allVisibleSelected = pending.isNotEmpty &&
                visibleSelectedItems.length == pending.length;

            return Scaffold(
              backgroundColor: OnDemandUI.lightBg,
              appBar: OnDemandUI.buildAppBar(
                context,
                title: context.tr(
                  'صندوق الاستيراد والحجر الصحي',
                  'AI Staging & Quarantine Inbox',
                ),
              ),
              body: Stack(
                children: [
                  Column(
                    children: [
                      Container(
                        padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
                        decoration: const BoxDecoration(
                          color: OnDemandUI.lightCard,
                          border: Border(
                            bottom: BorderSide(color: OnDemandUI.lightBorder),
                          ),
                        ),
                        child: Column(
                          children: [
                            if (!_selectionMode)
                              Row(
                                children: [
                                  Expanded(
                                    child: TextField(
                                      controller: _searchController,
                                      onChanged: (value) =>
                                          setState(() => _searchQuery = value),
                                      style: const TextStyle(
                                        fontFamily: OnDemandUI.fontFamily,
                                        color: OnDemandUI.brandNavy,
                                        fontSize: 13,
                                        fontWeight: FontWeight.w600,
                                      ),
                                      decoration:
                                      _softOrangeSearchDecoration(isArabic),
                                    ),
                                  ),
                                  if (pending.isNotEmpty) ...[
                                    const SizedBox(width: 8),
                                    SizedBox(
                                      height: 46,
                                      child: ElevatedButton.icon(
                                        onPressed: () {
                                          FocusManager.instance.primaryFocus
                                              ?.unfocus();
                                          setState(() {
                                            _selectionMode = true;
                                          });
                                        },
                                        style: ElevatedButton.styleFrom(
                                          backgroundColor: OnDemandUI.brandNavy,
                                          foregroundColor:
                                          OnDemandUI.brandOrange,
                                          elevation: 0,
                                          padding: const EdgeInsets.symmetric(
                                            horizontal: 11,
                                          ),
                                          shape: RoundedRectangleBorder(
                                            borderRadius:
                                            BorderRadius.circular(12),
                                          ),
                                        ),
                                        icon: const Icon(
                                          Icons.checklist_rounded,
                                          size: 18,
                                        ),
                                        label: Text(
                                          isArabic ? 'تحديد' : 'Select',
                                          style: const TextStyle(
                                            fontFamily: OnDemandUI.fontFamily,
                                            fontSize: 12,
                                            fontWeight: FontWeight.bold,
                                          ),
                                        ),
                                      ),
                                    ),
                                  ],
                                ],
                              )
                            else
                              Container(
                                height: 46,
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 10,
                                ),
                                decoration: BoxDecoration(
                                  color: OnDemandUI.brandOrange
                                      .withValues(alpha: 0.08),
                                  borderRadius: BorderRadius.circular(12),
                                  border: Border.all(
                                    color: OnDemandUI.brandOrange,
                                    width: 1.4,
                                  ),
                                ),
                                child: Row(
                                  children: [
                                    Container(
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 8,
                                        vertical: 3,
                                      ),
                                      decoration: BoxDecoration(
                                        color: OnDemandUI.brandNavy,
                                        borderRadius: BorderRadius.circular(8),
                                      ),
                                      child: Text(
                                        isArabic
                                            ? '${_formatCount(visibleSelectedItems.length, isArabic)} / ${_formatCount(pending.length, isArabic)}'
                                            : '${visibleSelectedItems.length} / ${pending.length}',
                                        style: const TextStyle(
                                          fontFamily: OnDemandUI.fontFamily,
                                          color: OnDemandUI.brandOrange,
                                          fontSize: 12,
                                          fontWeight: FontWeight.bold,
                                        ),
                                      ),
                                    ),
                                    const SizedBox(width: 8),
                                    Expanded(
                                      child: SizedBox(
                                        height: 34,
                                        child: ElevatedButton.icon(
                                          onPressed: () {
                                            setState(() {
                                              if (allVisibleSelected) {
                                                _selectedIds.clear();
                                              } else {
                                                _selectedIds.addAll(
                                                  pending.map((e) => e.id),
                                                );
                                              }
                                            });
                                          },
                                          style: ElevatedButton.styleFrom(
                                            backgroundColor: allVisibleSelected
                                                ? OnDemandUI.lightCard
                                                : OnDemandUI.brandOrange,
                                            foregroundColor:
                                            OnDemandUI.brandNavy,
                                            elevation: 0,
                                            side: BorderSide(
                                              color: allVisibleSelected
                                                  ? OnDemandUI.brandNavy
                                                  : OnDemandUI.brandOrange,
                                            ),
                                            padding: const EdgeInsets.symmetric(
                                              horizontal: 10,
                                            ),
                                            shape: RoundedRectangleBorder(
                                              borderRadius:
                                              BorderRadius.circular(9),
                                            ),
                                          ),
                                          icon: Icon(
                                            allVisibleSelected
                                                ? Icons.deselect_rounded
                                                : Icons.select_all_rounded,
                                            size: 17,
                                          ),
                                          label: Text(
                                            allVisibleSelected
                                                ? (isArabic
                                                ? 'إلغاء تحديد الكل'
                                                : 'Unselect All')
                                                : (isArabic
                                                ? 'تحديد الكل'
                                                : 'Select All'),
                                            maxLines: 1,
                                            overflow: TextOverflow.ellipsis,
                                            style: const TextStyle(
                                              fontFamily: OnDemandUI.fontFamily,
                                              fontSize: 12,
                                              fontWeight: FontWeight.bold,
                                            ),
                                          ),
                                        ),
                                      ),
                                    ),
                                    const SizedBox(width: 8),
                                    InkWell(
                                      onTap: () {
                                        setState(() {
                                          _selectionMode = false;
                                          _selectedIds.clear();
                                        });
                                      },
                                      borderRadius: BorderRadius.circular(8),
                                      child: Container(
                                        width: 34,
                                        height: 34,
                                        decoration: BoxDecoration(
                                          color: OnDemandUI.brandNavy,
                                          borderRadius:
                                          BorderRadius.circular(8),
                                          border: Border.all(
                                            color: OnDemandUI.brandOrange,
                                            width: 1.3,
                                          ),
                                        ),
                                        child: const Icon(
                                          Icons.close_rounded,
                                          color: OnDemandUI.brandOrange,
                                          size: 18,
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            const SizedBox(height: 8),
                            Row(
                              children: [
                                Expanded(
                                  child: _filterChip(
                                    key: 'all',
                                    label: isArabic
                                        ? 'الكل (${_formatCount(state.pendingStagingCount, isArabic)})'
                                        : 'All (${state.pendingStagingCount})',
                                  ),
                                ),
                                const SizedBox(width: 5),
                                Expanded(
                                  child: _filterChip(
                                    key: 'quarantine',
                                    label: isArabic
                                        ? 'حجر (${_formatCount(state.quarantineCount, isArabic)})'
                                        : 'Quar (${state.quarantineCount})',
                                  ),
                                ),
                                const SizedBox(width: 5),
                                Expanded(
                                  child: _filterChip(
                                    key: 'duplicates',
                                    label: isArabic
                                        ? 'تكرار (${_formatCount(state.duplicateCandidatesCount, isArabic)})'
                                        : 'Dup (${state.duplicateCandidatesCount})',
                                  ),
                                ),
                                const SizedBox(width: 5),
                                Expanded(
                                  child: _filterChip(
                                    key: 'low_trust',
                                    label: isArabic ? 'ثقة AI' : 'Trust',
                                  ),
                                ),
                              ],
                            ),
                            if (aiFailedCount > 0 || stockOverlapCount > 0) ...[
                              const SizedBox(height: 6),
                              Row(
                                children: [
                                  if (stockOverlapCount > 0)
                                    Expanded(
                                      child: _filterChip(
                                        key: 'stock_overlap',
                                        label: isArabic
                                            ? 'تقاطع مخزون (${_formatCount(stockOverlapCount, isArabic)})'
                                            : 'Stock Overlap ($stockOverlapCount)',
                                      ),
                                    ),
                                  if (stockOverlapCount > 0 &&
                                      aiFailedCount > 0)
                                    const SizedBox(width: 6),
                                  if (aiFailedCount > 0)
                                    Expanded(
                                      child: _filterChip(
                                        key: 'ai_failed',
                                        label: isArabic
                                            ? 'فشل AI (${_formatCount(aiFailedCount, isArabic)})'
                                            : 'AI Failed ($aiFailedCount)',
                                      ),
                                    ),
                                ],
                              ),
                            ],
                          ],
                        ),
                      ),
                      if (lastBatch != null)
                        Padding(
                          padding: const EdgeInsets.fromLTRB(16, 10, 16, 2),
                          child: InkWell(
                            onTap: _openLastBatchReportModal,
                            borderRadius: BorderRadius.circular(14),
                            child: Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 12,
                                vertical: 10,
                              ),
                              decoration: BoxDecoration(
                                color: OnDemandUI.lightCard,
                                borderRadius: BorderRadius.circular(14),
                                border: Border.all(
                                  color: OnDemandUI.brandOrange,
                                  width: 1.4,
                                ),
                                boxShadow: [
                                  BoxShadow(
                                    color: OnDemandUI.brandNavy
                                        .withValues(alpha: 0.06),
                                    blurRadius: 8,
                                    offset: const Offset(0, 2),
                                  ),
                                ],
                              ),
                              child: Row(
                                children: [
                                  Container(
                                    width: 36,
                                    height: 36,
                                    decoration: BoxDecoration(
                                      color: OnDemandUI.brandNavy,
                                      borderRadius: BorderRadius.circular(10),
                                    ),
                                    child: const Icon(
                                      Icons.receipt_long_rounded,
                                      size: 20,
                                      color: OnDemandUI.brandOrange,
                                    ),
                                  ),
                                  const SizedBox(width: 10),
                                  Expanded(
                                    child: Column(
                                      crossAxisAlignment:
                                      CrossAxisAlignment.start,
                                      children: [
                                        Text(
                                          isArabic
                                              ? 'تقرير آخر دفعة'
                                              : 'Last Batch Report',
                                          style: const TextStyle(
                                            fontFamily: OnDemandUI.fontFamily,
                                            color: OnDemandUI.brandNavy,
                                            fontSize: 12.5,
                                            fontWeight: FontWeight.bold,
                                          ),
                                        ),
                                        Text(
                                          isArabic
                                              ? 'أُضيف ${_formatCount(lastBatch.createdItems.length, isArabic)} من ${_formatCount(lastBatch.totalReceived, isArabic)}${lastBatch.skippedDuplicatesCount > 0 ? ' • مكرر: ${_formatCount(lastBatch.skippedDuplicatesCount, isArabic)}' : ''}'
                                              : 'Added ${lastBatch.createdItems.length}/${lastBatch.totalReceived}${lastBatch.skippedDuplicatesCount > 0 ? ' • Dup: ${lastBatch.skippedDuplicatesCount}' : ''}',
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: const TextStyle(
                                            fontFamily: OnDemandUI.fontFamily,
                                            color: OnDemandUI.lightMutedText,
                                            fontSize: 11.5,
                                            fontWeight: FontWeight.w600,
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                  const SizedBox(width: 8),
                                  Container(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 10,
                                      vertical: 6,
                                    ),
                                    decoration: BoxDecoration(
                                      color: OnDemandUI.brandOrange,
                                      borderRadius: BorderRadius.circular(9),
                                    ),
                                    child: Text(
                                      isArabic ? 'عرض التقرير' : 'View',
                                      style: const TextStyle(
                                        fontFamily: OnDemandUI.fontFamily,
                                        color: OnDemandUI.brandNavy,
                                        fontSize: 11.5,
                                        fontWeight: FontWeight.bold,
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ),
                      Expanded(
                        child: pending.isEmpty
                            ? Center(
                          child: Padding(
                            padding: const EdgeInsets.all(24),
                            child: Text(
                              context.tr(
                                'صندوق الاستيراد نظيف — ارفع صور كتالوج المورد بالـ AI من الزر بالأسفل',
                                'Staging inbox is clear — upload catalog photos via AI below',
                              ),
                              textAlign: TextAlign.center,
                              style: const TextStyle(
                                fontFamily: OnDemandUI.fontFamily,
                                color: OnDemandUI.lightMutedText,
                                fontSize: 13.5,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ),
                        )
                            : ListView.builder(
                          padding:
                          const EdgeInsets.fromLTRB(16, 10, 16, 96),
                          itemCount: pending.length,
                          itemBuilder: (context, index) {
                            return _buildStagingCard(
                              context,
                              pending[index],
                              index + 1,
                              state.config.aiConfidenceThreshold,
                              state.isBusy,
                              isArabic,
                            );
                          },
                        ),
                      ),
                      if (_selectionMode)
                        Container(
                          padding: const EdgeInsets.fromLTRB(14, 10, 14, 12),
                          decoration: const BoxDecoration(
                            color: OnDemandUI.lightCard,
                            border: Border(
                              top: BorderSide(
                                color: OnDemandUI.brandOrange,
                                width: 1.5,
                              ),
                            ),
                          ),
                          child: SafeArea(
                            top: false,
                            child: Column(
                              mainAxisSize: MainAxisSize.min,
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [
                                if (visibleSelectedItems.length >= 2) ...[
                                  SizedBox(
                                    height: 38,
                                    child: OutlinedButton.icon(
                                      onPressed: state.isBusy
                                          ? null
                                          : () =>
                                          _handleMergeSelectedAsOneProduct(
                                            visibleSelectedItems,
                                          ),
                                      style: OutlinedButton.styleFrom(
                                        backgroundColor: OnDemandUI.lightBg,
                                        foregroundColor: OnDemandUI.brandNavy,
                                        side: const BorderSide(
                                          color: OnDemandUI.brandOrange,
                                          width: 1.3,
                                        ),
                                        shape: RoundedRectangleBorder(
                                          borderRadius:
                                          BorderRadius.circular(10),
                                        ),
                                      ),
                                      icon: const Icon(
                                        Icons.layers_rounded,
                                        size: 17,
                                        color: OnDemandUI.brandOrange,
                                      ),
                                      label: Text(
                                        isArabic
                                            ? 'دمج ${_formatCount(visibleSelectedItems.length, isArabic)} كمنتج واحد'
                                            : 'Merge ${visibleSelectedItems.length} as One',
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: const TextStyle(
                                          fontFamily: OnDemandUI.fontFamily,
                                          fontSize: 12,
                                          fontWeight: FontWeight.bold,
                                        ),
                                      ),
                                    ),
                                  ),
                                  const SizedBox(height: 8),
                                ],
                                Row(
                                  children: [
                                    Expanded(
                                      flex: 3,
                                      child: SizedBox(
                                        height: 42,
                                        child: ElevatedButton.icon(
                                          onPressed: (state.isBusy ||
                                              visibleSelectedItems.isEmpty)
                                              ? null
                                              : () => _handleBatchApprove(
                                            visibleSelectedItems,
                                          ),
                                          style: ElevatedButton.styleFrom(
                                            backgroundColor:
                                            OnDemandUI.brandOrange,
                                            foregroundColor:
                                            OnDemandUI.brandNavy,
                                            elevation: 0,
                                            padding: const EdgeInsets.symmetric(
                                              horizontal: 10,
                                            ),
                                            shape: RoundedRectangleBorder(
                                              borderRadius:
                                              BorderRadius.circular(10),
                                            ),
                                          ),
                                          icon: const Icon(
                                            Icons.done_all_rounded,
                                            size: 18,
                                          ),
                                          label: Text(
                                            isArabic
                                                ? 'اعتماد (${_formatCount(visibleSelectedItems.length, isArabic)})'
                                                : 'Approve (${visibleSelectedItems.length})',
                                            maxLines: 1,
                                            softWrap: false,
                                            overflow: TextOverflow.fade,
                                            style: const TextStyle(
                                              fontFamily: OnDemandUI.fontFamily,
                                              fontSize: 12.5,
                                              fontWeight: FontWeight.bold,
                                            ),
                                          ),
                                        ),
                                      ),
                                    ),
                                    const SizedBox(width: 8),
                                    Expanded(
                                      flex: 2,
                                      child: SizedBox(
                                        height: 42,
                                        child: ElevatedButton.icon(
                                          onPressed: (state.isBusy ||
                                              visibleSelectedItems.isEmpty)
                                              ? null
                                              : () => _handleBatchReject(
                                            visibleSelectedItems
                                                .map((e) => e.id)
                                                .toList(),
                                          ),
                                          style: ElevatedButton.styleFrom(
                                            backgroundColor:
                                            OnDemandUI.brandNavy,
                                            foregroundColor:
                                            OnDemandUI.brandOrange,
                                            elevation: 0,
                                            padding: const EdgeInsets.symmetric(
                                              horizontal: 10,
                                            ),
                                            shape: RoundedRectangleBorder(
                                              borderRadius:
                                              BorderRadius.circular(10),
                                            ),
                                          ),
                                          icon: const Icon(
                                            Icons.delete_outline_rounded,
                                            size: 18,
                                          ),
                                          label: Text(
                                            isArabic ? 'حذف' : 'Delete',
                                            maxLines: 1,
                                            softWrap: false,
                                            overflow: TextOverflow.fade,
                                            style: const TextStyle(
                                              fontFamily: OnDemandUI.fontFamily,
                                              fontSize: 12.5,
                                              fontWeight: FontWeight.bold,
                                            ),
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
                    ],
                  ),
                  if (state.isBusy)
                    _buildCenterLoadingOverlay(state, isArabic),
                ],
              ),
              floatingActionButton: _selectionMode
                  ? null
                  : FloatingActionButton.extended(
                onPressed: state.isBusy ? null : _startBatchUploadFlow,
                backgroundColor: OnDemandUI.brandOrange,
                foregroundColor: OnDemandUI.brandNavy,
                icon: const Icon(Icons.auto_awesome_motion_rounded),
                label: Text(
                  context.tr('رفع جماعي بالـ AI', 'AI Batch Upload'),
                  style: const TextStyle(
                    fontFamily: OnDemandUI.fontFamily,
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ),
            );
          },
        ),
      ),
    );
  }

  Widget _filterChip({
    required String key,
    required String label,
  }) {
    final bool selected = _selectedFilter == key;
    return InkWell(
      onTap: () => setState(() => _selectedFilter = key),
      borderRadius: BorderRadius.circular(9),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 6),
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: selected ? OnDemandUI.brandNavy : OnDemandUI.lightBg,
          borderRadius: BorderRadius.circular(9),
          border: Border.all(
            color: selected ? OnDemandUI.brandOrange : OnDemandUI.lightBorder,
            width: selected ? 1.5 : 1,
          ),
        ),
        child: Text(
          label,
          maxLines: 1,
          softWrap: false,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(
            fontFamily: OnDemandUI.fontFamily,
            color: selected ? OnDemandUI.brandOrange : OnDemandUI.brandNavy,
            fontSize: 10.5,
            fontWeight: FontWeight.bold,
          ),
        ),
      ),
    );
  }

  Widget _buildStagingCard(
      BuildContext context,
      OnDemandStagingItemModel item,
      int itemNumber,
      double confidenceThreshold,
      bool isBusy,
      bool isArabic,
      ) {
    final OnDemandCubit cubit = context.read<OnDemandCubit>();

    final bool aiFailed = _isAiFailed(item);
    final bool isQuarantine =
        item.type == StagingItemType.quarantinePriceAnomaly;
    final bool isLowTrust = item.aiConfidenceScore < confidenceThreshold;
    final bool hasClean = _hasCleanImage(item);
    final List<String> cleanImages = _extractRealCleanImages(item);
    final String previewUrl =
    hasClean ? cleanImages.first : item.sourceImageUrl;
    final int anglesCount = item.allSourceImages.length;
    final bool isSelected = _selectedIds.contains(item.id);
    final ProductMatchResult? stockOverlap = _findStockOverlap(item);

    final bool highlighted = isSelected ||
        aiFailed ||
        isQuarantine ||
        isLowTrust ||
        stockOverlap != null;
    final Color cardBorderColor = highlighted
        ? OnDemandUI.brandOrange.withValues(alpha: 0.9)
        : OnDemandUI.brandOrange.withValues(alpha: 0.35);

    return GestureDetector(
      onLongPress: () {
        FocusManager.instance.primaryFocus?.unfocus();
        setState(() {
          _selectionMode = true;
          _selectedIds.add(item.id);
        });
      },
      onTap: _selectionMode
          ? () {
        setState(() {
          if (isSelected) {
            _selectedIds.remove(item.id);
          } else {
            _selectedIds.add(item.id);
          }
        });
      }
          : null,
      child: Container(
        margin: const EdgeInsets.only(bottom: 12),
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          color: isSelected
              ? OnDemandUI.brandOrange.withValues(alpha: 0.08)
              : OnDemandUI.lightCard,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(
            color: cardBorderColor,
            width: isSelected ? 2 : 1.2,
          ),
          boxShadow: [
            BoxShadow(
              color: OnDemandUI.brandNavy.withValues(alpha: 0.05),
              blurRadius: 10,
              offset: const Offset(0, 3),
            ),
          ],
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                if (_selectionMode) ...[
                  Icon(
                    isSelected
                        ? Icons.check_box_rounded
                        : Icons.check_box_outline_blank_rounded,
                    color: isSelected
                        ? OnDemandUI.brandOrange
                        : OnDemandUI.lightMutedText,
                    size: 22,
                  ),
                  const SizedBox(width: 8),
                ],
                Container(
                  constraints:
                  const BoxConstraints(minWidth: 34, minHeight: 30),
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 3,
                  ),
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    color: OnDemandUI.brandOrange,
                    borderRadius: BorderRadius.circular(9),
                  ),
                  child: Text(
                    _formatCount(itemNumber, isArabic),
                    style: const TextStyle(
                      fontFamily: OnDemandUI.fontFamily,
                      color: OnDemandUI.brandNavy,
                      fontSize: 16,
                      fontWeight: FontWeight.w900,
                      height: 1.1,
                    ),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    '${item.supplierName} • ${item.suggestedCategory}',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontFamily: OnDemandUI.fontFamily,
                      color: OnDemandUI.lightMutedText,
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
                if (anglesCount > 1) ...[
                  const SizedBox(width: 6),
                  _badge(
                    isArabic
                        ? '${_formatCount(anglesCount, isArabic)} زوايا'
                        : '$anglesCount angles',
                    filled: true,
                  ),
                ],
              ],
            ),
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 8),
              child: Divider(
                height: 1,
                color: OnDemandUI.lightBorder,
              ),
            ),
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                GestureDetector(
                  onTap: previewUrl.isNotEmpty
                      ? () => _openImageZoomDialog(
                    previewUrl,
                    caption: item.selectedName,
                  )
                      : null,
                  child: Container(
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(color: OnDemandUI.lightBorder),
                    ),
                    child: Stack(
                      children: [
                        ClipRRect(
                          borderRadius: BorderRadius.circular(11),
                          child: previewUrl.isNotEmpty
                              ? Image.network(
                            previewUrl,
                            width: 76,
                            height: 76,
                            fit: BoxFit.cover,
                            errorBuilder: (_, _, _) =>
                                _imgFallback(size: 76),
                          )
                              : _imgFallback(size: 76),
                        ),
                        Positioned(
                          bottom: 3,
                          left: 3,
                          child: Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 5,
                              vertical: 1.5,
                            ),
                            decoration: BoxDecoration(
                              color: OnDemandUI.brandNavy
                                  .withValues(alpha: 0.92),
                              borderRadius: BorderRadius.circular(5),
                              border: Border.all(
                                color: OnDemandUI.brandOrange,
                                width: 0.7,
                              ),
                            ),
                            child: Text(
                              hasClean
                                  ? (isArabic ? 'نظيفة' : 'Clean')
                                  : (isArabic ? 'مورد' : 'Raw'),
                              style: const TextStyle(
                                fontFamily: OnDemandUI.fontFamily,
                                color: OnDemandUI.brandOrange,
                                fontSize: 9,
                                fontWeight: FontWeight.bold,
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        item.selectedName.isNotEmpty
                            ? item.selectedName
                            : (isArabic ? 'بدون اسم' : 'Unnamed Item'),
                        style: const TextStyle(
                          fontFamily: OnDemandUI.fontFamily,
                          color: OnDemandUI.brandNavy,
                          fontSize: 14.5,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                      const SizedBox(height: 6),
                      Wrap(
                        spacing: 6,
                        runSpacing: 4,
                        children: [
                          _badge(item.contextualBadgeLabel(isArabic)),
                          _badge(
                            aiFailed
                                ? (isArabic ? 'فشل AI' : 'AI Failed')
                                : (isArabic
                                ? 'ثقة AI: ${_formatCount((item.aiConfidenceScore * 100).round(), isArabic)}%'
                                : 'AI: ${(item.aiConfidenceScore * 100).round()}%'),
                            filled: aiFailed,
                          ),
                          if (stockOverlap != null)
                            _badge(
                              isArabic ? 'موجود بالمخزون' : 'In Stock',
                              filled: true,
                            ),
                        ],
                      ),
                    ],
                  ),
                ),
              ],
            ),

            // بانر تنبيه التقاطع الفوري مع المخزون الفعلي
            if (stockOverlap != null) ...[
              const SizedBox(height: 8),
              _buildStockOverlapBanner(
                overlap: stockOverlap,
                supplierWholesale: item.extractedWholesalePrice,
                isArabic: isArabic,
              ),
            ],

            if (item.notes.isNotEmpty) ...[
              const SizedBox(height: 8),
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 7,
                ),
                decoration: BoxDecoration(
                  color: OnDemandUI.lightBg,
                  borderRadius: BorderRadius.circular(9),
                  border: Border.all(
                    color: OnDemandUI.brandOrange.withValues(alpha: 0.75),
                  ),
                ),
                child: Text(
                  item.notes,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontFamily: OnDemandUI.fontFamily,
                    color: OnDemandUI.brandNavy,
                    fontSize: 11.5,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            ],
            const SizedBox(height: 10),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
              decoration: BoxDecoration(
                color: OnDemandUI.lightBg,
                borderRadius: BorderRadius.circular(10),
                border: Border.all(color: OnDemandUI.lightBorder),
              ),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      isArabic
                          ? 'الجملة: ${OnDemandUI.formatMoney(context, item.extractedWholesalePrice)}'
                          : 'Cost: ${OnDemandUI.formatMoney(context, item.extractedWholesalePrice)}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontFamily: OnDemandUI.fontFamily,
                        color: OnDemandUI.lightMutedText,
                        fontSize: 12.5,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      isArabic
                          ? 'البيع: ${OnDemandUI.formatMoney(context, item.calculatedSellingPrice)}'
                          : 'Sell: ${OnDemandUI.formatMoney(context, item.calculatedSellingPrice)}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      textAlign: TextAlign.end,
                      style: const TextStyle(
                        fontFamily: OnDemandUI.fontFamily,
                        color: OnDemandUI.brandNavy,
                        fontSize: 12.5,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                  ),
                ],
              ),
            ),
            if (item.hasDuplicateMatch) ...[
              const SizedBox(height: 8),
              Text(
                item.isSameSupplierUpdate
                    ? (isArabic
                    ? 'موجود عند نفس المورد: "${item.matchedExistingProductName}"'
                    : 'Same supplier: "${item.matchedExistingProductName}"')
                    : (isArabic
                    ? 'مطابق لمنتج عند مورد آخر: "${item.matchedExistingProductName}"'
                    : 'Matches product: "${item.matchedExistingProductName}"'),
                style: const TextStyle(
                  fontFamily: OnDemandUI.fontFamily,
                  color: OnDemandUI.brandNavy,
                  fontSize: 11.5,
                  fontWeight: FontWeight.bold,
                ),
              ),
            ],
            if (!_selectionMode) ...[
              const SizedBox(height: 10),
              Row(
                children: [
                  Expanded(
                    child: OutlinedButton.icon(
                      onPressed: () => _openItemEditorModal(item),
                      style: OutlinedButton.styleFrom(
                        backgroundColor: OnDemandUI.lightCard,
                        foregroundColor: OnDemandUI.brandNavy,
                        side: const BorderSide(color: OnDemandUI.lightBorder),
                        padding: const EdgeInsets.symmetric(vertical: 9),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(10),
                        ),
                      ),
                      icon: const Icon(
                        Icons.tune_rounded,
                        size: 17,
                        color: OnDemandUI.brandOrange,
                      ),
                      label: Text(
                        isArabic ? 'تعديل' : 'Edit',
                        style: const TextStyle(
                          fontFamily: OnDemandUI.fontFamily,
                          fontSize: 12,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  if (aiFailed)
                    Expanded(
                      child: ElevatedButton.icon(
                        onPressed: isBusy
                            ? null
                            : () async {
                          if (!await _ensureOnline(context)) return;
                          await cubit.retryStagingAiAnalysis(item);
                        },
                        style: ElevatedButton.styleFrom(
                          backgroundColor: OnDemandUI.brandOrange,
                          foregroundColor: OnDemandUI.brandNavy,
                          elevation: 0,
                          padding: const EdgeInsets.symmetric(vertical: 9),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(10),
                          ),
                        ),
                        icon: const Icon(Icons.refresh_rounded, size: 17),
                        label: Text(
                          isArabic ? 'إعادة التحليل' : 'Retry',
                          style: const TextStyle(
                            fontFamily: OnDemandUI.fontFamily,
                            fontSize: 12,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                      ),
                    )
                  else if (item.hasDuplicateMatch)
                    Expanded(
                      child: ElevatedButton.icon(
                        onPressed: isBusy
                            ? null
                            : () => cubit.mergeStagingIntoProduct(
                          item: item,
                          targetProductId:
                          item.matchedExistingProductId,
                        ),
                        style: ElevatedButton.styleFrom(
                          backgroundColor: OnDemandUI.brandOrange,
                          foregroundColor: OnDemandUI.brandNavy,
                          elevation: 0,
                          padding: const EdgeInsets.symmetric(vertical: 9),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(10),
                          ),
                        ),
                        icon: Icon(
                          item.isSameSupplierUpdate
                              ? Icons.price_check_rounded
                              : Icons.merge_rounded,
                          size: 17,
                        ),
                        label: Text(
                          item.isSameSupplierUpdate
                              ? (isArabic ? 'تحديث السعر' : 'Update')
                              : (isArabic ? 'دمج كمورد' : 'Merge'),
                          style: const TextStyle(
                            fontFamily: OnDemandUI.fontFamily,
                            fontSize: 12,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                      ),
                    )
                  else
                    Expanded(
                      child: ElevatedButton.icon(
                        onPressed:
                        isBusy ? null : () => _handleQuickPublish(item),
                        style: ElevatedButton.styleFrom(
                          backgroundColor: OnDemandUI.brandOrange,
                          foregroundColor: OnDemandUI.brandNavy,
                          elevation: 0,
                          padding: const EdgeInsets.symmetric(vertical: 9),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(10),
                          ),
                        ),
                        icon: const Icon(Icons.publish_rounded, size: 17),
                        label: Text(
                          isArabic ? 'نشر' : 'Publish',
                          style: const TextStyle(
                            fontFamily: OnDemandUI.fontFamily,
                            fontSize: 12,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                      ),
                    ),
                  const SizedBox(width: 6),
                  InkWell(
                    onTap:
                    isBusy ? null : () => cubit.rejectStagingItem(item.id),
                    borderRadius: BorderRadius.circular(9),
                    child: Container(
                      width: 36,
                      height: 36,
                      alignment: Alignment.center,
                      decoration: BoxDecoration(
                        color: OnDemandUI.lightBg,
                        borderRadius: BorderRadius.circular(9),
                        border: Border.all(color: OnDemandUI.lightBorder),
                      ),
                      child: const Icon(
                        Icons.delete_outline_rounded,
                        color: OnDemandUI.brandNavy,
                        size: 19,
                      ),
                    ),
                  ),
                ],
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _imgFallback({double size = 72}) {
    return Container(
      width: size,
      height: size,
      color: OnDemandUI.lightBg,
      child: Icon(
        Icons.inventory_2_outlined,
        color: OnDemandUI.brandOrange,
        size: size * 0.4,
      ),
    );
  }

  Widget _badge(String text, {bool filled = false}) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
      decoration: BoxDecoration(
        color: filled
            ? OnDemandUI.brandNavy
            : OnDemandUI.brandOrange.withValues(alpha: 0.14),
        borderRadius: BorderRadius.circular(6),
        border: Border.all(
          color: filled
              ? OnDemandUI.brandNavy
              : OnDemandUI.brandOrange.withValues(alpha: 0.65),
        ),
      ),
      child: Text(
        text,
        style: TextStyle(
          fontFamily: OnDemandUI.fontFamily,
          color: filled ? OnDemandUI.brandOrange : OnDemandUI.brandNavy,
          fontSize: 10.5,
          fontWeight: FontWeight.bold,
        ),
      ),
    );
  }
}