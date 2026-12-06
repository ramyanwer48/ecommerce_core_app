import 'dart:io';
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
import 'package:ecommerce_core_app/features/on_demand/services/on_demand_ai_pipeline_service.dart';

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

  static final TextInputFormatter _decimalFormatter =
  FilteringTextInputFormatter.allow(RegExp(r'^\d*\.?\d{0,2}'));

  @override
  void initState() {
    super.initState();
    _lastHandledNonce = context.read<OnDemandCubit>().state.feedbackNonce;
  }

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  void _disposeControllersSafely(List<TextEditingController> controllers) {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      for (final ctrl in controllers) {
        try {
          ctrl.dispose();
        } catch (_) {}
      }
    });
  }

  /// فحص فوري للاتصال بالإنترنت قبل أي عملية AI أو بحث أو رفع
  Future<bool> _ensureOnline(BuildContext hostCtx) async {
    final online = await OnDemandUI.hasInternetConnection();
    if (!online && hostCtx.mounted) {
      await OnDemandUI.showOfflineDialog(hostCtx);
      return false;
    }
    return online;
  }

  String _cleanNum(double value) {
    return odRoundMoney(value)
        .toStringAsFixed(2)
        .replaceAll(RegExp(r'\.00$'), '');
  }

  String _fmtCount(int value, bool isArabic) {
    final s = value.toString();
    if (!isArabic) return s;
    const western = ['0', '1', '2', '3', '4', '5', '6', '7', '8', '9'];
    const arabic = ['٠', '١', '٢', '٣', '٤', '٥', '٦', '٧', '٨', '٩'];
    var out = s;
    for (int i = 0; i < 10; i++) {
      out = out.replaceAll(western[i], arabic[i]);
    }
    return out;
  }

  List<String> _extractRealCleanImages(OnDemandStagingItemModel item) {
    final sourceSet = item.allSourceImages.toSet();
    return item.cleanImages
        .map((u) => u.trim())
        .where((u) => u.isNotEmpty && !sourceSet.contains(u))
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
    final parts = <String>[];
    void addUnique(String raw) {
      final clean = raw.trim();
      if (clean.isEmpty) return;
      final joined = parts.join(' ').toLowerCase();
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

  /// بطاقة التحليل والبحث في منتصف الشاشة (أبيض فاتح + كحلي وبرتقالي)
  Widget _buildCenterLoadingOverlay(OnDemandState state, bool isArabic) {
    final hasBatch = state.batchTotal > 0;
    final progress = hasBatch
        ? (state.batchCurrent / state.batchTotal).clamp(0.0, 1.0)
        : null;
    final message = state.busyMessage.trim().isNotEmpty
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
                      ? '${_fmtCount(state.batchCurrent, isArabic)} / ${_fmtCount(state.batchTotal, isArabic)}'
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
    final TextDirection dir = Directionality.of(context);

    await showDialog<void>(
      context: context,
      barrierColor: Colors.black.withValues(alpha: 0.88),
      builder: (dialogCtx) {
        return Directionality(
          textDirection: dir,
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
                      onPressed: () => Navigator.of(dialogCtx).pop(),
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
                        maxHeight: MediaQuery.of(dialogCtx).size.height * 0.72,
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
    final cubit = context.read<OnDemandCubit>();

    await OnDemandUI.showDarkModal<void>(
      context: context,
      isLight: true,
      title: isArabic ? 'تقرير آخر دفعة' : 'Last Batch Report',
      maxHeightFactor: 0.86,
      builder: (modalCtx) {
        return BlocBuilder<OnDemandCubit, OnDemandState>(
          bloc: cubit,
          builder: (_, st) {
            final summary = st.lastBatchSummary;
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
                                ? 'المستلم: ${_fmtCount(summary.totalReceived, isArabic)}'
                                : 'Received: ${summary.totalReceived}',
                          ),
                          _badge(
                            isArabic
                                ? 'المضاف: ${_fmtCount(summary.createdItems.length, isArabic)}'
                                : 'Added: ${summary.createdItems.length}',
                            filled: true,
                          ),
                          _badge(
                            isArabic
                                ? 'المكرر: ${_fmtCount(summary.skippedDuplicatesCount, isArabic)}'
                                : 'Dup: ${summary.skippedDuplicatesCount}',
                          ),
                          if (summary.aiFailedCount > 0)
                            _badge(
                              isArabic
                                  ? 'فشل AI: ${_fmtCount(summary.aiFailedCount, isArabic)}'
                                  : 'AI Failed: ${summary.aiFailedCount}',
                            ),
                          if (summary.uploadFailedCount > 0)
                            _badge(
                              isArabic
                                  ? 'فشل رفع: ${_fmtCount(summary.uploadFailedCount, isArabic)}'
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
                        ? 'الصور المكررة المتخطّاة (${_fmtCount(summary.skippedDuplicates.length, isArabic)}):'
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
                    final idx = mapEntry.key + 1;
                    final dup = mapEntry.value;
                    final localExists = dup.localFilePath.isNotEmpty &&
                        File(dup.localFilePath).existsSync();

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
                                  dup.localFilePath,
                                  caption: isArabic
                                      ? 'مكرر ${_fmtCount(idx, isArabic)}'
                                      : 'Duplicate $idx',
                                  isLocalFile: true,
                                )
                                    : null,
                                child: ClipRRect(
                                  borderRadius: BorderRadius.circular(10),
                                  child: localExists
                                      ? Image.file(
                                    File(dup.localFilePath),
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
                                      '${_fmtCount(idx, isArabic)} - ${dup.reason}',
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
                                          ? 'مطابق مع: ${dup.matchedItemName.isNotEmpty ? dup.matchedItemName : 'عنصر بالصندوق'}'
                                          : 'Matched: ${dup.matchedItemName}',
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
                              if (dup.matchedImageUrl.isNotEmpty) ...[
                                const SizedBox(width: 8),
                                GestureDetector(
                                  onTap: () => _openImageZoomDialog(
                                    dup.matchedImageUrl,
                                    caption: dup.matchedItemName,
                                  ),
                                  child: ClipRRect(
                                    borderRadius: BorderRadius.circular(8),
                                    child: Image.network(
                                      dup.matchedImageUrl,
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
                                onPressed: st.isBusy
                                    ? null
                                    : () async {
                                  if (!await _ensureOnline(modalCtx)) {
                                    return;
                                  }
                                  await cubit
                                      .forceImportSkippedDuplicate(dup);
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
    final cubit = context.read<OnDemandCubit>();

    OnDemandStagingItemModel primary = items.first;
    for (final it in items) {
      final scoreIt = (it.modelNumber.isNotEmpty ? 2 : 0) +
          (it.extractedWholesalePrice > 0 ? 2 : 0) +
          it.aiConfidenceScore;
      final scorePrimary = (primary.modelNumber.isNotEmpty ? 2 : 0) +
          (primary.extractedWholesalePrice > 0 ? 2 : 0) +
          primary.aiConfidenceScore;
      if (scoreIt > scorePrimary) {
        primary = it;
      }
    }

    String selectedPrimaryId = primary.id;
    bool reanalyzeWithAi = true;

    final confirmed = await OnDemandUI.showDarkModal<bool>(
      context: context,
      isLight: true,
      title: isArabic
          ? 'دمج ${_fmtCount(items.length, isArabic)} كروت في منتج واحد'
          : 'Merge ${items.length} Cards',
      maxHeightFactor: 0.78,
      builder: (modalCtx) {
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
                ...items.map((it) {
                  final isChosen = it.id == selectedPrimaryId;
                  return GestureDetector(
                    onTap: () =>
                        setModalState(() => selectedPrimaryId = it.id),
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
                            child: it.sourceImageUrl.isNotEmpty
                                ? Image.network(
                              it.sourceImageUrl,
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
                                  it.selectedName,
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
                                  '${it.brand} ${it.modelNumber} • ${OnDemandUI.formatMoney(context, it.extractedWholesalePrice)}',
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
                        onChanged: (v) =>
                            setModalState(() => reanalyzeWithAi = v),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 14),
                Row(
                  children: [
                    Expanded(
                      child: OutlinedButton(
                        onPressed: () => Navigator.of(modalCtx).pop(false),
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
                        onPressed: () => Navigator.of(modalCtx).pop(true),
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
      final chosenPrimary = items.firstWhere(
            (i) => i.id == selectedPrimaryId,
        orElse: () => items.first,
      );
      final ok = await cubit.mergeSelectedStagingItemsIntoOne(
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

  Future<bool> _confirmPublishWithoutCleanImage(BuildContext hostCtx) async {
    FocusManager.instance.primaryFocus?.unfocus();
    final bool isArabic = context.isArabicRead;
    final confirmed = await OnDemandUI.showDarkModal<bool>(
      context: hostCtx,
      isLight: true,
      title: isArabic ? 'تنبيه: بدون صورة نظيفة' : 'Warning: No Clean Image',
      maxHeightFactor: 0.42,
      builder: (modalCtx) {
        return Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: OnDemandUI.lightCard,
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: OnDemandUI.brandOrange),
              ),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Icon(
                    Icons.warning_amber_rounded,
                    color: OnDemandUI.brandOrange,
                    size: 22,
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      isArabic
                          ? 'لم يتم اختيار صورة نظيفة بعد. النشر الآن سيعرض صورة المورد.'
                          : 'No clean image yet. Publishing will use the supplier photo.',
                      style: const TextStyle(
                        fontFamily: OnDemandUI.fontFamily,
                        color: OnDemandUI.brandNavy,
                        fontSize: 12.5,
                        fontWeight: FontWeight.w600,
                        height: 1.45,
                      ),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 16),
            Row(
              children: [
                Expanded(
                  child: OutlinedButton(
                    onPressed: () => Navigator.of(modalCtx).pop(false),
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
                        fontSize: 12,
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: ElevatedButton(
                    onPressed: () => Navigator.of(modalCtx).pop(true),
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
                      isArabic ? 'نشر بصورة المورد' : 'Publish Raw',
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

  Future<String?> _cropSupplierImageAndUpload(String sourceImageUrl) async {
    FocusManager.instance.primaryFocus?.unfocus();
    final bool isArabic = context.isArabicRead;
    File? tempFile;
    try {
      final uri = Uri.tryParse(sourceImageUrl.trim());
      if (uri == null) {
        throw Exception('رابط صورة المصدر غير صالح');
      }

      final resp = await http
          .get(uri, headers: GoogleImageService.browserHeaders)
          .timeout(const Duration(seconds: 25));
      if (resp.statusCode != 200 || resp.bodyBytes.isEmpty) {
        throw Exception('تعذر تحميل صورة المصدر (${resp.statusCode})');
      }

      final tempDir = await getTemporaryDirectory();
      tempFile = File(
        '${tempDir.path}/od_crop_src_${DateTime.now().millisecondsSinceEpoch}.jpg',
      );
      await tempFile.writeAsBytes(resp.bodyBytes);

      final cropped = await ImageCropper().cropImage(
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
    final cubit = context.read<OnDemandCubit>();
    final suppliers = cubit.state.suppliers
        .where((s) => s.isActive && !s.isArchived)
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
              (s) => OnDemandPickerOption(
            value: s,
            label: s.name,
            subtitle: s.pickupArea.isNotEmpty ? s.pickupArea : null,
            icon: Icons.storefront_rounded,
          ),
        )
            .toList(),
      );
    }

    if (chosenSupplier == null || !mounted) return;
    final selectedSupplier = chosenSupplier;

    final sourceChoice = await OnDemandUI.showOptionPickerModal<String>(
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
        final pickedList = await _picker.pickMultiImage();
        for (final x in pickedList) {
          if (x.path.isNotEmpty) {
            files.add(File(x.path));
          }
        }
      } else {
        final shot = await _picker.pickImage(source: ImageSource.camera);
        if (shot != null && shot.path.isNotEmpty) {
          files.add(File(shot.path));
        }
      }
    } catch (e) {
      if (!mounted) return;
      final cleanErr =
      e.toString().replaceFirst(RegExp(r'^Exception:\s*'), '').trim();
      await OnDemandUI.showStatusDialog(
        context: context,
        title: isArabic ? 'تعذر قراءة الصور' : 'Pick Failed',
        message: cleanErr,
        isError: true,
      );
      return;
    }

    if (files.isEmpty || !mounted) return;

    await Future.delayed(const Duration(milliseconds: 200));
    if (!mounted) return;

    final captionCtrl = TextEditingController();
    bool isMultiAngleSingleProduct = false;
    final bool canUseMultiAngle = files.length > 1 && files.length <= 8;

    final proceed = await OnDemandUI.showDarkModal<bool>(
      context: context,
      isLight: true,
      title: isArabic
          ? 'رفع ${_fmtCount(files.length, isArabic)} صورة بالـ AI'
          : 'AI Batch (${files.length} images)',
      maxHeightFactor: 0.65,
      builder: (sheetCtx) {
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
                  controller: captionCtrl,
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
                    onPressed: () => Navigator.of(sheetCtx).pop(true),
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
    final caption = captionCtrl.text.trim();
    _disposeControllersSafely([captionCtrl]);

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
    final cubit = context.read<OnDemandCubit>();
    if (!_hasCleanImage(item)) {
      final proceed = await _confirmPublishWithoutCleanImage(context);
      if (!proceed || !mounted) return;
    }
    await cubit.approveStagingAsNew(item, lockManualPrice: false);
  }

  Future<void> _handleBatchApprove(List<OnDemandStagingItemModel> items) async {
    if (items.isEmpty) return;
    FocusManager.instance.primaryFocus?.unfocus();
    final bool isArabic = context.isArabicRead;
    final cubit = context.read<OnDemandCubit>();

    final int withoutCleanCount = items
        .where((i) => !i.hasDuplicateMatch && !_hasCleanImage(i))
        .length;

    final confirmed = await OnDemandUI.showDarkModal<bool>(
      context: context,
      isLight: true,
      title: isArabic
          ? 'اعتماد ${_fmtCount(items.length, isArabic)} عنصر'
          : 'Approve ${items.length} Items',
      maxHeightFactor: 0.44,
      builder: (modalCtx) {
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
                      ? '${_fmtCount(withoutCleanCount, isArabic)} منتج بدون صورة نظيفة (سيُنشر بصورة المورد).'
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
                    onPressed: () => Navigator.of(modalCtx).pop(false),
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
                    onPressed: () => Navigator.of(modalCtx).pop(true),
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
    final cubit = context.read<OnDemandCubit>();

    final confirmed = await OnDemandUI.showDarkModal<bool>(
      context: context,
      isLight: true,
      title: isArabic
          ? 'حذف ${_fmtCount(ids.length, isArabic)} عنصر'
          : 'Delete ${ids.length} Items',
      maxHeightFactor: 0.36,
      builder: (modalCtx) {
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
                    onPressed: () => Navigator.of(modalCtx).pop(false),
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
                    onPressed: () => Navigator.of(modalCtx).pop(true),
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
    final cubit = context.read<OnDemandCubit>();
    final config = cubit.state.config;

    final nameCtrl = TextEditingController(
      text: _isAiFailed(item) ? '' : item.selectedName,
    );
    final brandCtrl = TextEditingController(text: item.brand);
    final modelCtrl = TextEditingController(text: item.modelNumber);
    final wholesaleCtrl = TextEditingController(
      text: item.extractedWholesalePrice > 0
          ? _cleanNum(item.extractedWholesalePrice)
          : '',
    );
    final sellingCtrl = TextEditingController(
      text: item.calculatedSellingPrice > 0
          ? _cleanNum(item.calculatedSellingPrice)
          : '',
    );
    final descCtrl = TextEditingController(text: item.aiGeneratedDescription);

    final allControllers = [
      nameCtrl,
      brandCtrl,
      modelCtrl,
      wholesaleCtrl,
      sellingCtrl,
      descCtrl,
    ];

    String mainCategory =
    OnDemandTaxonomy.categories.containsKey(item.suggestedCategory)
        ? item.suggestedCategory
        : 'Uncategorized';
    List<String> subCats = OnDemandTaxonomy.subCategoriesFor(mainCategory);
    String subCategory = subCats.contains(item.suggestedSubCategory)
        ? item.suggestedSubCategory
        : subCats.first;

    List<String> cleanImages = _extractRealCleanImages(item);
    final List<String> allSourcePhotos = item.allSourceImages;
    int selectedSourceIndex = 0;

    final OnDemandSupplierModel? supplierObj = cubit.state.suppliers
        .where((s) => s.id == item.supplierId)
        .cast<OnDemandSupplierModel?>()
        .firstWhere((_) => true, orElse: () => null);

    double computeAutoSelling(double wholesale) {
      if (wholesale <= 0) return 0.0;
      return config.calculateSellingPrice(
        wholesale,
        supplierCustomPercent: supplierObj?.customProfitPercent,
        supplierCustomFloorEgp: supplierObj?.customMinProfitFloorEgp,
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
        String val,
        void Function(void Function()) setModalState,
        ) {
      final w = odParseDouble(val);
      if (w > 0 && !lockManualPrice) {
        final calc = computeAutoSelling(w);
        setModalState(() {
          sellingCtrl.text = _cleanNum(calc);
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

              return Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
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
                                          ? 'صور المورد (${_fmtCount(allSourcePhotos.length, isArabic)} زوايا)'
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
                                            final croppedUrl =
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
                                itemBuilder: (_, idx) {
                                  final active = idx == selectedSourceIndex;
                                  return GestureDetector(
                                    onTap: () => setModalState(
                                          () => selectedSourceIndex = idx,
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
                                          allSourcePhotos[idx],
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
                              ? 'الصور النظيفة (${_fmtCount(cleanImages.length, isArabic)})'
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
                        itemBuilder: (_, idx) {
                          final url = cleanImages[idx];
                          return Stack(
                            children: [
                              GestureDetector(
                                onTap: () => _openImageZoomDialog(
                                  url,
                                  caption: isArabic
                                      ? 'صورة نظيفة ${_fmtCount(idx + 1, isArabic)}'
                                      : 'Clean Image ${idx + 1}',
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
                                        () => cleanImages.removeAt(idx),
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

                      final initialQuery = _buildGoogleSearchQuery(
                        name: nameCtrl.text,
                        brand: brandCtrl.text,
                        model: modelCtrl.text,
                        subCategory: subCategory,
                      );

                      final pickedUrls = await showDialog<List<String>>(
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
                      children: item.aiNameSuggestions.map((sug) {
                        final active = nameCtrl.text.trim() == sug.trim();
                        return InkWell(
                          onTap: () =>
                              setModalState(() => nameCtrl.text = sug),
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
                              sug,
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
                    controller: nameCtrl,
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
                          controller: brandCtrl,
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
                          controller: modelCtrl,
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
                          controller: wholesaleCtrl,
                          keyboardType: const TextInputType.numberWithOptions(
                            decimal: true,
                          ),
                          inputFormatters: [_decimalFormatter],
                          onChanged: (v) =>
                              recalculateSellingFromWholesale(v, setModalState),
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
                          controller: sellingCtrl,
                          keyboardType: const TextInputType.numberWithOptions(
                            decimal: true,
                          ),
                          inputFormatters: [_decimalFormatter],
                          onChanged: (v) {
                            final entered = odParseDouble(v);
                            final autoSell = computeAutoSelling(
                              odParseDouble(wholesaleCtrl.text),
                            );
                            final shouldLock = entered > 0 &&
                                autoSell > 0 &&
                                (entered - autoSell).abs() > 0.5;
                            if (shouldLock != lockManualPrice) {
                              setModalState(() => lockManualPrice = shouldLock);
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
                          onChanged: (val) {
                            setModalState(() {
                              lockManualPrice = val;
                              if (!val) {
                                final w = odParseDouble(wholesaleCtrl.text);
                                if (w > 0) {
                                  sellingCtrl.text =
                                      _cleanNum(computeAutoSelling(w));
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
                      final picked =
                      await OnDemandUI.showOptionPickerModal<String>(
                        context: ctx,
                        isLight: true,
                        title: isArabic ? 'القسم الرئيسي' : 'Main Category',
                        selectedValue: mainCategory,
                        options: OnDemandTaxonomy.mainCategories
                            .map(
                              (c) => OnDemandPickerOption(
                            value: c,
                            label: c,
                            icon: Icons.folder_outlined,
                          ),
                        )
                            .toList(),
                      );
                      if (picked != null && ctx.mounted) {
                        setModalState(() {
                          mainCategory = picked;
                          subCats = OnDemandTaxonomy.subCategoriesFor(picked);
                          subCategory = subCats.first;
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
                      final picked =
                      await OnDemandUI.showOptionPickerModal<String>(
                        context: ctx,
                        isLight: true,
                        title: isArabic ? 'القسم الفرعي' : 'Sub-Category',
                        selectedValue: subCategory,
                        options: subCats
                            .map(
                              (s) => OnDemandPickerOption(
                            value: s,
                            label: s,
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
                          if (nameCtrl.text.trim().isEmpty) return;
                          if (!await _ensureOnline(ctx)) return;
                          if (!ctx.mounted) return;
                          setModalState(() => isGeneratingDesc = true);
                          final generated = await cubit
                              .generateAiDescription(nameCtrl.text.trim());
                          if (!ctx.mounted) return;
                          setModalState(() {
                            isGeneratingDesc = false;
                            if (generated != null &&
                                generated.isNotEmpty) {
                              descCtrl.text = generated;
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
                    controller: descCtrl,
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

                  // أزرار الإلغاء والحفظ والاعتماد بألوان الهوية فقط (كحلي وبرتقالي)
                  Row(
                    children: [
                      Expanded(
                        child: OutlinedButton(
                          onPressed: isSubmitting
                              ? null
                              : () {
                            FocusManager.instance.primaryFocus
                                ?.unfocus();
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
                            FocusManager.instance.primaryFocus
                                ?.unfocus();
                            setModalState(() => isSubmitting = true);
                            final updatedDraft = item.copyWith(
                              selectedName: nameCtrl.text.trim(),
                              brand: brandCtrl.text.trim(),
                              modelNumber: modelCtrl.text.trim(),
                              suggestedCategory: mainCategory,
                              suggestedSubCategory: subCategory,
                              extractedWholesalePrice:
                              odParseDouble(wholesaleCtrl.text),
                              calculatedSellingPrice:
                              odParseDouble(sellingCtrl.text),
                              aiGeneratedDescription: descCtrl.text.trim(),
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
                            FocusManager.instance.primaryFocus
                                ?.unfocus();
                            if (cleanImages.isEmpty) {
                              final proceed =
                              await _confirmPublishWithoutCleanImage(
                                ctx,
                              );
                              if (!proceed || !ctx.mounted) return;
                            }

                            setModalState(() => isSubmitting = true);
                            final readyItem = item.copyWith(
                              selectedName: nameCtrl.text.trim(),
                              brand: brandCtrl.text.trim(),
                              modelNumber: modelCtrl.text.trim(),
                              suggestedCategory: mainCategory,
                              suggestedSubCategory: subCategory,
                              extractedWholesalePrice:
                              odParseDouble(wholesaleCtrl.text),
                              calculatedSellingPrice:
                              odParseDouble(sellingCtrl.text),
                              aiGeneratedDescription: descCtrl.text.trim(),
                              cleanImages: cleanImages,
                            );
                            final ok = await cubit.approveStagingAsNew(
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
        listenWhen: (prev, curr) =>
        curr.feedbackNonce != _lastHandledNonce &&
            curr.feedbackNonce != prev.feedbackNonce,
        listener: (context, state) {
          _lastHandledNonce = state.feedbackNonce;
          if (!mounted || ModalRoute.of(context)?.isCurrent != true) return;

          final cubit = context.read<OnDemandCubit>();
          final bool useArabic = context.isArabicRead;

          if (state.errorMessage != null && state.errorMessage!.isNotEmpty) {
            OnDemandUI.showStatusDialog(
              context: context,
              title: useArabic ? 'تنبيه' : 'Notice',
              message: state.errorMessage,
              isError: true,
            );
            cubit.clearFeedback();
          } else if (state.successMessage != null &&
              state.successMessage!.isNotEmpty) {
            OnDemandUI.showStatusDialog(
              context: context,
              title: useArabic ? 'تم' : 'Done',
              message: state.successMessage,
            );
            cubit.clearFeedback();
          }
        },
        child: BlocBuilder<OnDemandCubit, OnDemandState>(
          builder: (context, state) {
            final allPending = state.pendingStagingItems;
            final int aiFailedCount = allPending.where(_isAiFailed).length;
            final lastBatch = state.lastBatchSummary;

            final pending = allPending.where((item) {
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
              if (_searchQuery.trim().isNotEmpty) {
                final q = _searchQuery.trim().toLowerCase();
                return item.selectedName.toLowerCase().contains(q) ||
                    item.supplierName.toLowerCase().contains(q) ||
                    item.modelNumber.toLowerCase().contains(q) ||
                    item.brand.toLowerCase().contains(q);
              }
              return true;
            }).toList();

            final visibleSelectedItems =
            pending.where((i) => _selectedIds.contains(i.id)).toList();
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
                      // شريط البحث + التحديد الكامل + الفلاتر الظاهرة كلها بدون سكرول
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
                                      onChanged: (v) =>
                                          setState(() => _searchQuery = v),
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
                                            ? '${_fmtCount(visibleSelectedItems.length, isArabic)} / ${_fmtCount(pending.length, isArabic)}'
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

                            // كل الفلاتر ظاهرة قدامك مرة واحدة بدون سكرول أفقي
                            Row(
                              children: [
                                Expanded(
                                  child: _filterChip(
                                    key: 'all',
                                    label: isArabic
                                        ? 'الكل (${_fmtCount(state.pendingStagingCount, isArabic)})'
                                        : 'All (${state.pendingStagingCount})',
                                  ),
                                ),
                                const SizedBox(width: 5),
                                Expanded(
                                  child: _filterChip(
                                    key: 'quarantine',
                                    label: isArabic
                                        ? 'حجر (${_fmtCount(state.quarantineCount, isArabic)})'
                                        : 'Quar (${state.quarantineCount})',
                                  ),
                                ),
                                const SizedBox(width: 5),
                                Expanded(
                                  child: _filterChip(
                                    key: 'duplicates',
                                    label: isArabic
                                        ? 'تكرار (${_fmtCount(state.duplicateCandidatesCount, isArabic)})'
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
                            if (aiFailedCount > 0) ...[
                              const SizedBox(height: 6),
                              Align(
                                alignment: AlignmentDirectional.centerStart,
                                child: _filterChip(
                                  key: 'ai_failed',
                                  label: isArabic
                                      ? 'فشل AI (${_fmtCount(aiFailedCount, isArabic)})'
                                      : 'AI Failed ($aiFailedCount)',
                                ),
                              ),
                            ],
                          ],
                        ),
                      ),

                      // بطاقة «تقرير آخر دفعة» تظهر تلقائياً بعد أي دفعة رفع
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
                                              ? 'أُضيف ${_fmtCount(lastBatch.createdItems.length, isArabic)} من ${_fmtCount(lastBatch.totalReceived, isArabic)}${lastBatch.skippedDuplicatesCount > 0 ? ' • مكرر: ${_fmtCount(lastBatch.skippedDuplicatesCount, isArabic)}' : ''}'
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

                      // شريط تنفيذ العمليات الجماعية السفلي (اعتماد / حذف / دمج كمنتج واحد)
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
                                            ? 'دمج ${_fmtCount(visibleSelectedItems.length, isArabic)} كمنتج واحد'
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
                                                ? 'اعتماد (${_fmtCount(visibleSelectedItems.length, isArabic)})'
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
    final selected = _selectedFilter == key;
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
    final cubit = context.read<OnDemandCubit>();

    final bool aiFailed = _isAiFailed(item);
    final bool isQuarantine =
        item.type == StagingItemType.quarantinePriceAnomaly;
    final bool isLowTrust = item.aiConfidenceScore < confidenceThreshold;
    final bool hasClean = _hasCleanImage(item);
    final List<String> cleanImgs = _extractRealCleanImages(item);
    final String previewUrl =
    hasClean ? cleanImgs.first : item.sourceImageUrl;
    final int anglesCount = item.allSourceImages.length;
    final bool isSelected = _selectedIds.contains(item.id);

    final bool highlighted = isSelected || aiFailed || isQuarantine || isLowTrust;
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
                  constraints: const BoxConstraints(minWidth: 34, minHeight: 30),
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
                    _fmtCount(itemNumber, isArabic),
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
                        ? '${_fmtCount(anglesCount, isArabic)} زوايا'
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
                                ? 'ثقة AI: ${_fmtCount((item.aiConfidenceScore * 100).round(), isArabic)}%'
                                : 'AI: ${(item.aiConfidenceScore * 100).round()}%'),
                            filled: aiFailed,
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ],
            ),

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